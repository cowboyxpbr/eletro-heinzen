import '../widgets/equipamentos_os_widget.dart';
import 'package:url_launcher/url_launcher.dart';
import '../servico_licenca_bugs.dart';
import '../modulo_documentos.dart';
// ============================================================================
// TORRE DE CONTROLE ÚNICA: GERIR CICLO DE O.S.
// lib/screens/os_admin_page.dart
// ============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../app_base.dart';
import '../models/os_model.dart';
import '../models/agenda_os_model.dart';

class TelaOSAdmin extends StatefulWidget {
  const TelaOSAdmin({super.key});

  @override
  State<TelaOSAdmin> createState() => _TelaOSAdminState();
}

class _TelaOSAdminState extends State<TelaOSAdmin> {
  final Map<String, String> _mapaDocClientesAdm = {};
  List<DadosCliente> _listaClientesCache = [];
  late final Stream<List<Map<String, dynamic>>> _stream;
  List<UsuarioApp> _tecnicos = [];
  String _filtroStatus = 'A Decidir';
  String _filtroPesquisa = '';
  bool _mostrarBusca = false;

  List<UsuarioApp> get _tecnicosDeCampo => _tecnicos;

  bool _alertaProgramadasExibidoSessao = false;

  bool _ehOSProgramada(OrdemServico os) {
    final ag = AgendaOSHelper.extrair(os.descricaoProblema);
    if (ag != null && ag.ehAgendada) return true;
    if (os.prioridade.trim().toLowerCase() == 'programada') return true;
    return os.descricaoProblema.toUpperCase().contains('[PROGRAMADA:');
  }

  DateTime? _dataProgramadaOS(OrdemServico os) {
    final ag = AgendaOSHelper.extrair(os.descricaoProblema);
    if (ag != null && ag.dataHoraLocal != null) return ag.dataHoraLocal;
    final m = RegExp(r'\[PROGRAMADA:\s*(\d{2}/\d{2}/\d{4})\]', caseSensitive: false).firstMatch(os.descricaoProblema);
    if (m != null) {
      try {
        return DateFormat('dd/MM/yyyy').parse(m.group(1)!);
      } catch (_) {}
    }
    return AgendaOSHelper.parsearDataAberturaPadrao(os.dataAbertura);
  }

  int? _diasParaAgendamentoOS(OrdemServico os) {
    final dt = _dataProgramadaOS(os);
    if (dt == null) return null;
    final agora = DateTime.now();
    final hoje = DateTime(agora.year, agora.month, agora.day);
    final alvo = DateTime(dt.year, dt.month, dt.day);
    return alvo.difference(hoje).inDays;
  }

  bool _programadaLiberadaD1(OrdemServico os) {
    if (!_ehOSProgramada(os)) return false;
    final st = os.status.trim().toLowerCase();
    if (st != 'pendente') return false;
    final dias = _diasParaAgendamentoOS(os);
    return dias == null || dias <= 1;
  }

  void _dispararAlertaProgramadasD1(List<OrdemServico> liberadas) {
    if (_alertaProgramadasExibidoSessao || liberadas.isEmpty || !mounted) return;
    _alertaProgramadasExibidoSessao = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      SystemSound.play(SystemSoundType.alert);
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Colors.tealAccent, width: 1.6),
          ),
          title: const Row(
            children: [
              Icon(Icons.notifications_active_rounded, color: Colors.tealAccent, size: 24),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'O.S. Programadas Liberadas (D-1 / Hoje)',
                  style: TextStyle(color: Colors.tealAccent, fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Há ${liberadas.length} O.S. programada(s) pronta(s) para despacho (1 dia antes ou na data):',
                    style: const TextStyle(color: corTextoClaro, fontSize: 12.5),
                  ),
                  const SizedBox(height: 10),
                  ...liberadas.map((o) {
                    final dt = _dataProgramadaOS(o);
                    final dias = _diasParaAgendamentoOS(o) ?? 0;
                    final dtStr = dt != null ? DateFormat('dd/MM/yyyy').format(dt) : o.dataAbertura;
                    final badge = dias < 0 ? 'ATRASADA' : (dias == 0 ? 'HOJE' : 'AMANHÃ (D-1)');
                    return Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF142030),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.tealAccent.withOpacity(0.45)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('O.S. #${o.numeroOS} • ${o.cliente}', style: const TextStyle(color: corTextoClaro, fontWeight: FontWeight.bold, fontSize: 12)),
                          Text('📅 $dtStr ($badge)', style: const TextStyle(color: Colors.tealAccent, fontSize: 11, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fechar', style: TextStyle(color: Colors.grey))),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.tealAccent, foregroundColor: Colors.black),
              icon: const Icon(Icons.send_rounded, size: 15),
              label: const Text('Ir para A Decidir / Despachar', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5)),
              onPressed: () {
                Navigator.pop(ctx);
                if (mounted) setState(() => _filtroStatus = 'A Decidir');
              },
            ),
          ],
        ),
      );
    });
  }

  String _formatarLaudoNumerado(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    String limpo = CicloOSHelper.limparObservacaoTecnico(raw)
        .replaceAll(RegExp(r'Itens executados:[^|\r\n]*\|\s*', caseSensitive: false), '')
        .trim();
    if (limpo.isEmpty) return '';

    limpo = limpo.replaceAllMapped(
      RegExp(r'(?<!^)\s*(?=\[[A-ZÀ-Ú0-9\s\./#_-]{3,}\]\s*:?)'),
      (m) => '\n',
    );

    final partesBrutas = limpo.split(RegExp(r'\r?\n|\s+\|\s+'));
    final List<String> itens = [];
    for (final p in partesBrutas) {
      final s = p.trim().replaceFirst(RegExp(r'^[•\-\*]\s*'), '').trim();
      if (s.isNotEmpty && !itens.contains(s)) {
        itens.add(s);
      }
    }
    if (itens.isEmpty) return limpo;
    final sb = StringBuffer();
    for (int i = 0; i < itens.length; i++) {
      if (i > 0) sb.writeln();
      sb.write('${i + 1}. ${itens[i]}');
    }
    return sb.toString();
  }

    @override
  void initState() {
    super.initState();
    _stream = ServicoLicencaBugs.streamTabelaSegura('ordens_servico', orderBy: 'id', ascending: false);
    _carregarTecnicosECache();
    _carregarDocsSupabaseAdm();
  }

  Future<void> _carregarTecnicosECache() async {
    try {
      final res = await Supabase.instance.client.from('usuarios').select().order('nome');
      _tecnicos = (res as List).map((m) => UsuarioApp.fromMap(m)).toList();
    } catch (_) {
      _tecnicos = await CacheOffline.carregarUsuariosLocais();
    }
    _carregarClientesCache();
    if (mounted) setState(() {});
  }

  Future<void> _carregarDocsSupabaseAdm() async {
    try {
      final locais = await CacheOffline.carregarClientesLocal();
      for (final c in locais) {
        if (c.nome.trim().isNotEmpty && c.documento.trim().isNotEmpty) {
          _mapaDocClientesAdm[c.nome.trim().toLowerCase()] = c.documento.trim();
        }
      }
      final res = await supabase.from('clientes').select('nome, cpf_cnpj');
      for (final c in res) {
        final n = (c['nome'] ?? '').toString().trim().toLowerCase();
        final d = (c['cpf_cnpj'] ?? '').toString().trim();
        if (n.isNotEmpty && d.isNotEmpty) _mapaDocClientesAdm[n] = d;
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _carregarClientesCache() async {
    try {
      final locais = await CacheOffline.carregarClientesLocal();
      if (mounted) setState(() => _listaClientesCache = locais);
      final res = await supabase.from('clientes').select().timeout(const Duration(seconds: 10));
      if (res.isNotEmpty) {
        final remotos = (res as List).map((m) => DadosCliente.fromMap(Map<String, dynamic>.from(m))).toList();
        if (mounted) setState(() => _listaClientesCache = remotos);
      }
    } catch (_) {}
  }

  void _abrirBuscaCliente(
    StateSetter setDialogState,
    TextEditingController clienteC,
    TextEditingController foneC,
    TextEditingController endC, [
    TextEditingController? docC,
    TextEditingController? respC,
    TextEditingController? emailC,
    TextEditingController? bairroC,
    TextEditingController? cidadeC,
    TextEditingController? compC,
  ]) {
    showModalBottomSheet(
      context: context,
      backgroundColor: corCardFundo,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        side: BorderSide(color: corCianoEletrico),
      ),
      builder: (ctx) {
        String busca = '';
        return StatefulBuilder(
          builder: (ctx, setB) {
            final filtrados = _listaClientesCache.where((c) {
              if (busca.isEmpty) return true;
              final b = busca.toLowerCase();
              return c.nome.toLowerCase().contains(b) ||
                  c.telefone.toLowerCase().contains(b) ||
                  c.endereco.toLowerCase().contains(b);
            }).toList();

            return SafeArea(
              child: Container(
                height: MediaQuery.of(ctx).size.height * 0.7,
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          '🔍 Selecionar Cliente Cadastrado',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: corCianoEletrico),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, color: Colors.grey, size: 20),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      autofocus: true,
                      decoration: const InputDecoration(
                        hintText: 'Buscar por nome, telefone ou endereço...',
                        prefixIcon: Icon(Icons.search, color: corCianoEletrico, size: 18),
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      ),
                      onChanged: (v) => setB(() => busca = v),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: filtrados.isEmpty
                          ? const Center(
                              child: Text('Nenhum cliente cadastrado encontrado.', style: TextStyle(color: Colors.grey, fontSize: 12)),
                            )
                          : ListView.builder(
                              itemCount: filtrados.length,
                              itemBuilder: (_, idx) {
                                final cli = filtrados[idx];
                                return Card(
                                  margin: const EdgeInsets.only(bottom: 6),
                                  child: ListTile(
                                    dense: true,
                                    leading: const CircleAvatar(
                                      radius: 16,
                                      backgroundColor: Color(0x3300D4FF),
                                      child: Icon(Icons.person, color: corCianoEletrico, size: 18),
                                    ),
                                    title: Text(cli.nome, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.white)),
                                    subtitle: Text(
                                      "${cli.telefone.isNotEmpty ? '📞 ${cli.telefone}' : ''} ${cli.endereco.isNotEmpty ? '• 📍 ${cli.endereco}' : ''}".trim(),
                                      style: const TextStyle(fontSize: 11, color: Colors.grey),
                                    ),
                                    onTap: () {
                                      setDialogState(() {
                                        clienteC.text = cli.nome;
                                        foneC.text = cli.telefone;
                                        endC.text = cli.endereco;
                                        docC?.text = cli.documento;
                                        respC?.text = cli.responsavel;
                                        emailC?.text = cli.email;
                                        bairroC?.text = cli.bairro;
                                        cidadeC?.text = cli.cidade;
                                        compC?.text = cli.complemento;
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
              ),
            );
          },
        );
      },
    );
  }

  void _abrirDialogEquipamento({
    required BuildContext parentCtx,
    EquipamentoRelatorio? eqEdit,
    required void Function(EquipamentoRelatorio eqSalvo) onSalvar,
  }) {
    final tipoC = TextEditingController(text: eqEdit?.tipo ?? '');
    final marcaC = TextEditingController(text: eqEdit?.marca ?? '');
    final modeloC = TextEditingController(text: eqEdit?.modelo ?? '');
    final potC = TextEditingController(text: eqEdit?.potencia ?? '');
    final tenC = TextEditingController(text: eqEdit?.tensao ?? '');

    showDialog(
      context: parentCtx,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corCianoEletrico)),
        title: Text(eqEdit != null ? '✏️ Editar Equipamento' : '⚙️ Adicionar Equipamento', style: const TextStyle(color: corCianoEletrico, fontSize: 15)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: tipoC, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Tipo (Ex: Bomba, Motor) *', isDense: true)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: TextField(controller: marcaC, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Marca', isDense: true))),
                const SizedBox(width: 8),
                Expanded(child: TextField(controller: modeloC, decoration: const InputDecoration(labelText: 'Modelo', isDense: true))),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: TextField(controller: potC, decoration: const InputDecoration(labelText: 'Potência', isDense: true))),
                const SizedBox(width: 8),
                Expanded(child: TextField(controller: tenC, decoration: const InputDecoration(labelText: 'Tensão', isDense: true))),
              ]),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black),
            child: const Text('Salvar'),
            onPressed: () {
              if (tipoC.text.trim().isEmpty) return;
              onSalvar(EquipamentoRelatorio(
                tipo: tipoC.text.trim(),
                marca: marcaC.text.trim().isNotEmpty ? marcaC.text.trim() : '-',
                modelo: modeloC.text.trim().isNotEmpty ? modeloC.text.trim() : '-',
                potencia: potC.text.trim().isNotEmpty ? potC.text.trim() : '-',
                tensao: tenC.text.trim().isNotEmpty ? tenC.text.trim() : '-',
              ));
              Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
  }

  void _abrirDialogItemPeca({
    required BuildContext parentCtx,
    String? itemEdit,
    required void Function(String itemSalvo) onSalvar,
  }) {
    final itemC = TextEditingController(text: itemEdit ?? '');

    showDialog(
      context: parentCtx,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corCianoEletrico)),
        title: Text(itemEdit != null ? '✏️ Editar Peça / Serviço' : '➕ Adicionar Peça / Serviço', style: const TextStyle(color: corCianoEletrico, fontSize: 15)),
        content: TextField(
          controller: itemC,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: 'Descrição da Peça ou Serviço *',
            hintText: 'Ex: 1x Troca de selo mecânico e rolamento 6204',
            alignLabelWithHint: true,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black),
            child: const Text('Salvar'),
            onPressed: () {
              final limpo = CicloOSHelper.ocultarValoresParaTecnico(itemC.text.trim());
              if (limpo.isEmpty) return;
              onSalvar(limpo);
              Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
  }

  void _modalCriarNovaOS() {
    final clienteC = TextEditingController();
    final foneC = TextEditingController();
    final endC = TextEditingController();
    final docC = TextEditingController();
    final respC = TextEditingController();
    final emailC = TextEditingController();
    final bairroC = TextEditingController();
    final cidadeC = TextEditingController();
    final compC = TextEditingController();
    final probC = TextEditingController();
    final List<EquipamentoRelatorio> equips = [];
    final List<String> itensPecas = [];

    final listaTec = _tecnicosDeCampo.isNotEmpty ? _tecnicosDeCampo : _tecnicos;
        String destinoStart = 'Rua'; // 'Rua' | 'Bancada' | 'Programada'
    DateTime dataProgramada = DateTime.now().add(const Duration(days: 1));
    TimeOfDay horaProgramada = const TimeOfDay(hour: 8, minute: 0);
    List<String> zapsSelecionadosStart = [];
    String prioridade = 'Normal';
    String tecSel = listaTec.isNotEmpty ? listaTec.first.usuario.trim().toLowerCase() : 'tecnico';
    bool salvando = false;
    bool salvandoCliente = false;
    bool camposExpandidos = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corCianoEletrico)),
          title: const Row(
            children: [
              Icon(Icons.add_task_rounded, color: corCianoEletrico, size: 24),
              SizedBox(width: 8),
              Expanded(child: Text('Start de Nova O.S.', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white))),
            ],
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: clienteC,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(labelText: 'Nome do Cliente / Empresa *', isDense: true),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        icon: const Icon(Icons.search, color: corCianoEletrico, size: 24),
                        tooltip: 'Buscar Cliente Cadastrado',
                        onPressed: () => _abrirBuscaCliente(setD, clienteC, foneC, endC, docC, respC, emailC, bairroC, cidadeC, compC),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: foneC, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Telefone / WhatsApp', isDense: true))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: docC, decoration: const InputDecoration(labelText: 'CPF ou CNPJ', isDense: true))),
                    ],
                  ),
                  Builder(builder: (_) {
                    final cNome = clienteC.text.trim().toLowerCase();
                    DadosCliente? cliMatch;
                    if (cNome.isNotEmpty) {
                      cliMatch = _listaClientesCache.where((c) =>
                          c.nome.trim().toLowerCase() == cNome ||
                          cNome.contains(c.nome.trim().toLowerCase()) ||
                          c.nome.trim().toLowerCase().contains(cNome)).firstOrNull;
                    }
                    final sFone = (cliMatch?.telefone ?? foneC.text).trim();
                    final sNome = (cliMatch?.responsavel ?? '').trim().isNotEmpty ? cliMatch!.responsavel.trim() : 'Síndico';
                    final zFone = (cliMatch?.zeladorWhatsapp ?? '').trim();
                    final zNome = (cliMatch?.zelador ?? '').trim().isNotEmpty ? cliMatch!.zelador.trim() : 'Zelador';
                    final aFone = (cliMatch?.administradoraWhatsapp ?? '').trim();
                    final aNome = (cliMatch?.administradora ?? '').trim().isNotEmpty ? cliMatch!.administradora.trim() : 'Administradora';

                    if (sFone.isEmpty && zFone.isEmpty && aFone.isEmpty) return const SizedBox.shrink();

                    final totalDisp = [sFone, zFone, aFone].where((f) => f.isNotEmpty).length;
                    String resumo = 'Toque para escolher destinatários';
                    if (zapsSelecionadosStart.isNotEmpty) {
                      resumo = '${zapsSelecionadosStart.length} contato(s) selecionado(s)';
                    }

                    return Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(top: 6),
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: corVerdeWhats.withOpacity(0.6)),
                          backgroundColor: const Color(0xFF142030),
                          foregroundColor: corVerdeWhats,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        icon: const Icon(Icons.contact_phone_rounded, size: 16),
                        label: Text('👥 Destinatários / WhatsApp: $resumo ($totalDisp disp.)', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                        onPressed: () {
                          showDialog(
                            context: ctx,
                            builder: (dCtx) => StatefulBuilder(
                              builder: (dCtx, setBox) => AlertDialog(
                                backgroundColor: corCardFundo,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: corVerdeWhats)),
                                title: const Row(
                                  children: [
                                    Icon(Icons.mark_chat_read_rounded, color: corVerdeWhats, size: 20),
                                    SizedBox(width: 8),
                                    Expanded(child: Text('Escolha os Contatos para Notificar', style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.bold))),
                                  ],
                                ),
                                content: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (sFone.isNotEmpty)
                                      CheckboxListTile(
                                        value: zapsSelecionadosStart.contains(sFone),
                                        dense: true,
                                        activeColor: corVerdeWhats,
                                        title: Text('👔 Síndico: $sNome', style: const TextStyle(fontSize: 11.5, color: Colors.white, fontWeight: FontWeight.bold)),
                                        subtitle: Text(sFone, style: const TextStyle(fontSize: 10.5, color: Colors.grey)),
                                        onChanged: (v) {
                                          setBox(() {
                                            if (v == true) { zapsSelecionadosStart.add(sFone); foneC.text = sFone; }
                                            else { zapsSelecionadosStart.remove(sFone); }
                                          });
                                          setD(() {});
                                        },
                                      ),
                                    if (zFone.isNotEmpty)
                                      CheckboxListTile(
                                        value: zapsSelecionadosStart.contains(zFone),
                                        dense: true,
                                        activeColor: Colors.amberAccent,
                                        title: Text('🔧 Zelador: $zNome', style: const TextStyle(fontSize: 11.5, color: Colors.white, fontWeight: FontWeight.bold)),
                                        subtitle: Text(zFone, style: const TextStyle(fontSize: 10.5, color: Colors.grey)),
                                        onChanged: (v) {
                                          setBox(() {
                                            if (v == true) { zapsSelecionadosStart.add(zFone); foneC.text = zFone; }
                                            else { zapsSelecionadosStart.remove(zFone); }
                                          });
                                          setD(() {});
                                        },
                                      ),
                                    if (aFone.isNotEmpty)
                                      CheckboxListTile(
                                        value: zapsSelecionadosStart.contains(aFone),
                                        dense: true,
                                        activeColor: Colors.purpleAccent,
                                        title: Text('🏢 Adm: $aNome', style: const TextStyle(fontSize: 11.5, color: Colors.white, fontWeight: FontWeight.bold)),
                                        subtitle: Text(aFone, style: const TextStyle(fontSize: 10.5, color: Colors.grey)),
                                        onChanged: (v) {
                                          setBox(() {
                                            if (v == true) { zapsSelecionadosStart.add(aFone); foneC.text = aFone; }
                                            else { zapsSelecionadosStart.remove(aFone); }
                                          });
                                          setD(() {});
                                        },
                                      ),
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: TextButton.icon(
                                            icon: const Icon(Icons.select_all_rounded, size: 14, color: corCianoEletrico),
                                            label: const Text('Marcar Todos', style: TextStyle(fontSize: 11, color: corCianoEletrico)),
                                            onPressed: () {
                                              setBox(() {
                                                zapsSelecionadosStart = [sFone, if (zFone.isNotEmpty) zFone, if (aFone.isNotEmpty) aFone];
                                              });
                                              setD(() {});
                                            },
                                          ),
                                        ),
                                        ElevatedButton(
                                          style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white),
                                          child: const Text('OK', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5)),
                                          onPressed: () => Navigator.pop(dCtx),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    );
                  }),
                  const SizedBox(height: 8),
TextField(controller: endC, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Endereço Completo (Rua e Nº)', isDense: true)),
                  if (camposExpandidos) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: bairroC, decoration: const InputDecoration(labelText: 'Bairro', isDense: true))),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(controller: cidadeC, decoration: const InputDecoration(labelText: 'Cidade', isDense: true))),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(controller: compC, decoration: const InputDecoration(labelText: 'Complemento / Referência', isDense: true)),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: respC, decoration: const InputDecoration(labelText: 'Responsável / Contato', isDense: true))),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(controller: emailC, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'E-mail', isDense: true))),
                      ],
                    ),
                  ],
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                        onPressed: () => setD(() => camposExpandidos = !camposExpandidos),
                        child: Text(camposExpandidos ? '▲ Menos detalhes' : '▼ Mais dados cadastrais', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                      ),
                      TextButton.icon(
                        style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2)),
                        icon: salvandoCliente
                            ? const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2, color: corCianoEletrico))
                            : const Icon(Icons.person_add, size: 14, color: corCianoEletrico),
                        label: const Text('Salvar no Cadastro', style: TextStyle(color: corCianoEletrico, fontSize: 11, fontWeight: FontWeight.bold)),
                        onPressed: salvandoCliente
                            ? null
                            : () async {
                                final n = clienteC.text.trim();
                                if (n.isEmpty) {
                                  ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(backgroundColor: Colors.amber, content: Text('Preencha o nome do cliente antes de salvar!')));
                                  return;
                                }
                                setD(() => salvandoCliente = true);
                                try {
                                  final novo = DadosCliente(
                                    nome: n,
                                    telefone: foneC.text.trim(),
                                    endereco: endC.text.trim(),
                                    documento: docC.text.trim(),
                                    responsavel: respC.text.trim(),
                                    email: emailC.text.trim(),
                                    bairro: bairroC.text.trim(),
                                    cidade: cidadeC.text.trim(),
                                    complemento: compC.text.trim(),
                                  );
                                  final locais = await CacheOffline.carregarClientesLocal();
                                  locais.removeWhere((item) => item.nome.trim().toLowerCase() == n.toLowerCase());
                                  locais.insert(0, novo);
                                  await CacheOffline.salvarClientesLocal(locais);

                                  try {
                                    await supabase.from('clientes').insert({
                                      'nome': novo.nome,
                                      'telefone': novo.telefone,
                                      'endereco': novo.endereco,
                                      'cpf_cnpj': novo.documento,
                                      'responsavel': novo.responsavel,
                                      'email': novo.email,
                                      'bairro': novo.bairro,
                                      'cidade': novo.cidade,
                                      'complemento': novo.complemento,
                                    });
                                  } catch (_) {}

                                  if (mounted) setState(() => _listaClientesCache = locais);
                                  if (ctx.mounted) {
                                    ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(backgroundColor: Colors.green, content: Text('✅ Cliente salvo no cadastro!')));
                                  }
                                } catch (e) {
                                  if (ctx.mounted) {
                                    ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro: $e')));
                                  }
                                } finally {
                                  if (ctx.mounted) setD(() => salvandoCliente = false);
                                }
                              },
                      ),
                    ],
                  ),
                  const Divider(height: 14),
                  const Text('DESTINO & AGENDAMENTO DA O.S.:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      ChoiceChip(
                        label: const Text('🚗 Rua / Campo', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                        selected: destinoStart == 'Rua',
                        selectedColor: corCianoEletrico,
                        onSelected: (_) => setD(() => destinoStart = 'Rua'),
                      ),
                      ChoiceChip(
                        label: const Text('🛠️ Bancada / Oficina', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                        selected: destinoStart == 'Bancada',
                        selectedColor: Colors.orangeAccent,
                        onSelected: (_) => setD(() => destinoStart = 'Bancada'),
                      ),
                      ChoiceChip(
                        label: const Text('📅 O.S. Programada', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                        selected: destinoStart == 'Programada',
                        selectedColor: Colors.purpleAccent,
                        onSelected: (_) => setD(() => destinoStart = 'Programada'),
                      ),
                    ],
                  ),
                  if (destinoStart == 'Programada') ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E1430),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.purpleAccent.withOpacity(0.5)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.alarm_on_rounded, color: Colors.purpleAccent, size: 16),
                              const SizedBox(width: 5),
                              Text('Data Programada: ${DateFormat('dd/MM/yyyy').format(dataProgramada)}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 11.5)),
                              const Spacer(),
                              TextButton.icon(
                                style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                                icon: const Icon(Icons.calendar_month_rounded, size: 14, color: Colors.purpleAccent),
                                label: const Text('Alterar Data', style: TextStyle(fontSize: 11, color: Colors.purpleAccent)),
                                onPressed: () async {
                                  final pick = await showDatePicker(
                                    context: ctx,
                                    initialDate: dataProgramada,
                                    firstDate: DateTime.now(),
                                    lastDate: DateTime.now().add(const Duration(days: 730)),
                                  );
                                  if (pick != null) setD(() => dataProgramada = pick);
                                },
                              ),
                            ],
                          ),
                          const Text('🔔 Disparo Automático: Alarme 1 dia antes (D-1) e no dia do atendimento (D-0)', style: TextStyle(color: Colors.white70, fontSize: 10)),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Equipamentos (${equips.length}):', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                      TextButton.icon(
                        style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                        icon: const Icon(Icons.add, size: 14, color: corCianoEletrico),
                        label: const Text('+ Equipamento', style: TextStyle(fontSize: 11, color: corCianoEletrico)),
                        onPressed: () => _abrirDialogEquipamento(
                          parentCtx: ctx,
                          onSalvar: (eq) => setD(() => equips.add(eq)),
                        ),
                      ),
                    ],
                  ),
                  if (equips.isNotEmpty)
                    Wrap(
                      spacing: 6,
                      children: equips.asMap().entries.map((e) => Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text("${e.value.tipo} • ${e.value.marca}", style: const TextStyle(fontSize: 10.5)),
                        onDeleted: () => setD(() => equips.removeAt(e.key)),
                      )).toList(),
                    ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: probC,
                    minLines: 2,
                    maxLines: 4,
                    decoration: const InputDecoration(labelText: 'Solicitação / Parecer Técnico *', alignLabelWithHint: true),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Peças / Serviços (${itensPecas.length}):', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                      TextButton.icon(
                        style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                        icon: const Icon(Icons.add, size: 14, color: corCianoEletrico),
                        label: const Text('+ Item', style: TextStyle(fontSize: 11, color: corCianoEletrico)),
                        onPressed: () => _abrirDialogItemPeca(
                          parentCtx: ctx,
                          onSalvar: (it) => setD(() => itensPecas.add(it)),
                        ),
                      ),
                    ],
                  ),
                  if (itensPecas.isNotEmpty)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: itensPecas.asMap().entries.map((e) => Row(
                        children: [
                          Expanded(child: Text("• ${e.value}", style: const TextStyle(fontSize: 11, color: corTextoClaro))),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.close, size: 14, color: Colors.redAccent),
                            onPressed: () => setD(() => itensPecas.removeAt(e.key)),
                          ),
                        ],
                      )).toList(),
                    ),
                  const SizedBox(height: 8),
                  if (listaTec.isNotEmpty)
                    DropdownButtonFormField<String>(
                      value: listaTec.any((t) => t.usuario.trim().toLowerCase() == tecSel) ? tecSel : listaTec.first.usuario.trim().toLowerCase(),
                      dropdownColor: const Color(0xFF142030),
                      decoration: const InputDecoration(labelText: 'Funcionário Designado', isDense: true),
                      items: listaTec
                          .map((t) => DropdownMenuItem(
                                value: t.usuario.trim().toLowerCase(),
                                child: Text(t.nome, style: const TextStyle(fontSize: 12)),
                              ))
                          .toList(),
                      onChanged: (v) => setD(() => tecSel = v ?? tecSel),
                    ),
                  if (destinoStart == 'Rua') ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      value: prioridade,
                      dropdownColor: const Color(0xFF142030),
                      decoration: const InputDecoration(labelText: 'Prioridade', isDense: true),
                      items: const [
                        DropdownMenuItem(value: 'Normal', child: Text('Normal', style: TextStyle(color: corTextoClaro, fontSize: 12))),
                        DropdownMenuItem(value: 'Urgente', child: Text('⚡ Urgente', style: TextStyle(color: Colors.amberAccent, fontSize: 12))),
                        DropdownMenuItem(value: 'Emergência', child: Text('🚨 Emergência', style: TextStyle(color: Colors.redAccent, fontSize: 12))),
                        DropdownMenuItem(value: 'Plantão', child: Text('🌙 Plantão', style: TextStyle(color: Colors.purpleAccent, fontSize: 12))),
                      ],
                      onChanged: (v) => setD(() => prioridade = v ?? 'Normal'),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black),
              onPressed: salvando
                  ? null
                  : () async {
                      final c = clienteC.text.trim();
                      final p = probC.text.trim();
                      if (c.isEmpty || p.isEmpty) {
                        ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(backgroundColor: Colors.amber, content: Text('Preencha cliente e descrição!')));
                        return;
                      }
                      setD(() => salvando = true);
                      try {
                        final numOS = "OS-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}";
                        final bool ehBancada = destinoStart == 'Bancada';
                        final bool ehProgramada = destinoStart == 'Programada';
                        final strDataProg = DateFormat('dd/MM/yyyy').format(dataProgramada);
                        final etapaTit = ehProgramada ? 'PROGRAMADA ($strDataProg)' : (ehBancada ? 'BANCADA / OFICINA' : 'RUA / CAMPO');
                        final descEstruturada = CicloOSHelper.montarDescricaoEstruturada(
                          solicitacaoInicial: ehProgramada ? '[PROGRAMADA: $strDataProg] $p' : p,
                          itensPecas: itensPecas,
                          etapaTitulo: etapaTit,
                          etapaCorpo: ehProgramada ? 'Instruções: Atendimento programado para $strDataProg' : 'Instruções: Atendimento inicial',
                        );
                        final dados = {
                          'numero_os': numOS,
                          'cliente': c,
                          'telefone': foneC.text.trim(),
                          'endereco': endC.text.trim(),
                          'descricao_problema': descEstruturada,
                          'tecnico_designado': tecSel.trim().toLowerCase(),
                          'prioridade': ehProgramada ? 'Programada' : (ehBancada ? 'Oficina' : prioridade),
                          'status': ehBancada ? CicloOSStatus.emBancada : CicloOSStatus.pendenteRua,
                          'data_abertura': ehProgramada ? strDataProg : DateFormat('dd/MM/yyyy • HH:mm').format(DateTime.now()),
                          'visualizado_pelo_tecnico': false,
                        };

                        if (ehProgramada) {
                          try {
                            final dtVespera = dataProgramada.subtract(const Duration(days: 1));
                            final strVespera = DateFormat('dd/MM/yyyy').format(dtVespera);
                            final notasExistentes = await CacheOffline.carregarNotasLocal();
                            notasExistentes.removeWhere((n) => n.id == 'alm_d1_$numOS' || n.id == 'alm_d0_$numOS');
                            notasExistentes.add(NotaApp(
                              id: 'alm_d1_$numOS',
                              titulo: '🔔 O.S. #$numOS PROGRAMADA PARA AMANHÃ!',
                              conteudo: 'Cliente: $c\nEndereço: ${endC.text.trim()}\nAtendimento amanhã ($strDataProg).',
                              dataHora: '🔔 ALARME: $strVespera 08:00',
                            ));
                            notasExistentes.add(NotaApp(
                              id: 'alm_d0_$numOS',
                              titulo: '🔔 O.S. #$numOS É HOJE!',
                              conteudo: 'Cliente: $c\nEndereço: ${endC.text.trim()}\nAtendimento hoje ($strDataProg).',
                              dataHora: '🔔 ALARME: $strDataProg 08:00',
                            ));
                            await CacheOffline.salvarNotasLocal(notasExistentes);
                          } catch (_) {}
                        }
                        try {
                          final ins = await supabase.from('ordens_servico').insert(dados).select('id').timeout(const Duration(seconds: 6));
                          if (equips.isNotEmpty && ins.isNotEmpty && ins.first['id'] != null) {
                            try {
                              await supabase.from('ordens_servico').update({
                                'equipamentos': equips.map((e) => e.toMap()).toList(),
                              }).eq('id', ins.first['id']).timeout(const Duration(seconds: 5));
                            } catch (_) {}
                          }
                        } catch (_) {
                          await ServicoLicencaBugs.aplicarUpdateLocalEEnfileirarOS(
                            numeroOS: numOS,
                            dados: {
                              ...dados,
                              if (equips.isNotEmpty) 'equipamentos': equips.map((e) => e.toMap()).toList(),
                            },
                            ehInsert: true,
                          );
                        }
                        try {
                          if (ehBancada) {
                            await ServicoNotificacaoOneSignal.enviarNotificacaoOficina(
                              tecnicoLogin: tecSel.trim().toLowerCase(),
                              numeroOS: numOS,
                              cliente: c,
                            );
                          } else {
                            await ServicoNotificacaoOneSignal.enviarNotificacaoOS(
                              tecnicoLogin: tecSel.trim().toLowerCase(),
                              numeroOS: numOS,
                              cliente: c,
                              categoria: prioridade,
                            );
                          }
                        } catch (_) {}
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(backgroundColor: Colors.green, content: Text('✅ O.S. #$numOS iniciada em ${ehBancada ? 'Bancada' : 'Rua'}!')),
                          );
                        }
                      } catch (e) {
                        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro: $e')));
                      } finally {
                        if (ctx.mounted) setD(() => salvando = false);
                      }
                    },
              child: const Text('Criar e Despachar', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }
  /// Botão ÚNICO de edição da O.S. na Torre de Controle: Cliente, Equipamentos, Parecer, Peças/Itens, Técnico e Prioridade
  void _modalEditarOSCompleta(OrdemServico os) {
    final sec = CicloOSHelper.parsearDescricao(os.descricaoProblema);
    final nomeC = TextEditingController(text: os.cliente);
    final foneC = TextEditingController(text: os.telefone);
    final endC = TextEditingController(text: os.endereco);
    final solC = TextEditingController(text: sec.solicitacaoInicial);
    final obsTecC = TextEditingController(text: os.observacaoTecnico ?? '');

    final List<EquipamentoRelatorio> equips = List.from(os.equipamentos);
    final List<String> itensPecas = List.from(sec.itensPecas);

    final listaTec = _tecnicosDeCampo.isNotEmpty ? _tecnicosDeCampo : _tecnicos;
    String tecSel = os.tecnicoDesignado.trim().toLowerCase();
    if (listaTec.isNotEmpty && !listaTec.any((t) => t.usuario.trim().toLowerCase() == tecSel)) {
      final match = listaTec.where((t) => t.nome.trim().toLowerCase() == tecSel).firstOrNull;
      tecSel = (match ?? listaTec.first).usuario.trim().toLowerCase();
    }

    String prioSel = os.prioridade;
    if (!['Normal', 'Urgente', 'Emergência', 'Plantão', 'Oficina', 'GARANTIA'].contains(prioSel)) {
      prioSel = 'Normal';
    }

    bool salvando = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => Dialog.fullscreen(
          child: Scaffold(
            backgroundColor: corFundoApp,
            appBar: AppBar(
              backgroundColor: corCardFundo,
              leading: IconButton(
                icon: const Icon(Icons.close, color: Colors.white70),
                onPressed: () => Navigator.pop(ctx),
              ),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Editar O.S. #${os.numeroOS}', style: const TextStyle(color: corCianoEletrico, fontSize: 15.5, fontWeight: FontWeight.bold)),
                  Text('Status: ${os.status}', style: const TextStyle(color: Colors.grey, fontSize: 11)),
                ],
              ),
              actions: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white),
                    icon: salvando
                        ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                        : const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Salvar O.S.', style: TextStyle(fontWeight: FontWeight.bold)),
                    onPressed: salvando
                        ? null
                        : () async {
                            if (nomeC.text.trim().isEmpty || solC.text.trim().isEmpty) {
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                const SnackBar(backgroundColor: Colors.amber, content: Text('Preencha Cliente e Solicitação!')),
                              );
                              return;
                            }
                            setD(() => salvando = true);
                            try {
                              final descEstruturada = CicloOSHelper.montarDescricaoEstruturada(
                                solicitacaoInicial: solC.text.trim(),
                                itensPecas: itensPecas,
                                etapaTitulo: sec.etapaTitulo,
                                etapaCorpo: sec.etapaCorpo,
                              );
                              await ServicoOS.atualizarCicloOS(
                                id: os.id,
                                numeroOS: os.numeroOS,
                                novoStatus: os.status,
                                cliente: nomeC.text.trim(),
                                telefone: foneC.text.trim(),
                                endereco: endC.text.trim(),
                                prioridade: prioSel,
                                tecnicoDesignado: tecSel,
                                descricaoProblema: descEstruturada,
                                observacaoTecnico: obsTecC.text.trim(),
                                equipamentos: equips,
                              );
                              if (ctx.mounted) Navigator.pop(ctx);
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(backgroundColor: Colors.green, content: Text('✅ O.S. #${os.numeroOS} atualizada com sucesso!')),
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
                ),
              ],
            ),
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: corCardFundo, borderRadius: BorderRadius.circular(12), border: Border.all(color: corCianoEletrico.withOpacity(0.4))),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('DADOS DO CLIENTE', style: TextStyle(color: corCianoEletrico, fontSize: 11.5, fontWeight: FontWeight.bold)),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(side: const BorderSide(color: corCianoEletrico), visualDensity: VisualDensity.compact),
                                icon: const Icon(Icons.search, size: 14, color: corCianoEletrico),
                                label: const Text('Trocar / Buscar', style: TextStyle(fontSize: 11, color: corCianoEletrico)),
                                onPressed: () => _abrirBuscaCliente(setD, nomeC, foneC, endC),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          TextField(controller: nomeC, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Nome do Cliente / Condomínio *', isDense: true)),
                          const SizedBox(height: 8),
                          TextField(controller: foneC, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Telefone / WhatsApp', isDense: true)),
                          const SizedBox(height: 8),
                          TextField(controller: endC, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Endereço da Obra', isDense: true)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Equipamentos Avaliados (${equips.length}):', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: corCianoEletrico)),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black, visualDensity: VisualDensity.compact),
                          icon: const Icon(Icons.add, size: 15),
                          label: const Text('+ Equipamento', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          onPressed: () => _abrirDialogEquipamento(
                            parentCtx: ctx,
                            onSalvar: (eq) => setD(() => equips.add(eq)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (equips.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: corCardFundo, borderRadius: BorderRadius.circular(8)),
                        child: const Text('Nenhum equipamento vinculado.', style: TextStyle(color: Colors.grey, fontSize: 11.5)),
                      )
                    else
                      ...equips.asMap().entries.map((entry) {
                        final idx = entry.key;
                        final eq = entry.value;
                        return Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          color: corCardFundo,
                          child: ListTile(
                            dense: true,
                            leading: const Icon(Icons.settings, color: corCianoEletrico, size: 18),
                            title: Text(eq.tipo, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5, color: corTextoClaro)),
                            subtitle: Text("${eq.marca} • ${eq.modelo} • ${eq.potencia} • ${eq.tensao}", style: const TextStyle(fontSize: 10.5, color: corCianoSuave)),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.edit, size: 16, color: corCianoSuave),
                                  onPressed: () => _abrirDialogEquipamento(
                                    parentCtx: ctx,
                                    eqEdit: eq,
                                    onSalvar: (ed) => setD(() => equips[idx] = ed),
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.delete, size: 16, color: Colors.redAccent),
                                  onPressed: () => setD(() => equips.removeAt(idx)),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    const SizedBox(height: 12),
                    TextField(
                      controller: solC,
                      minLines: 3,
                      maxLines: 5,
                      decoration: const InputDecoration(
                        labelText: 'Solicitação / Parecer Técnico *',
                        alignLabelWithHint: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Peças & Serviços (${itensPecas.length}):', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: corCianoEletrico)),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black, visualDensity: VisualDensity.compact),
                          icon: const Icon(Icons.add, size: 15),
                          label: const Text('+ Adicionar Item', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          onPressed: () => _abrirDialogItemPeca(
                            parentCtx: ctx,
                            onSalvar: (it) => setD(() => itensPecas.add(it)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (itensPecas.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: corCardFundo, borderRadius: BorderRadius.circular(8)),
                        child: const Text('Nenhuma peça ou serviço listado ainda.', style: TextStyle(color: Colors.grey, fontSize: 11.5)),
                      )
                    else
                      ...itensPecas.asMap().entries.map((entry) {
                        final idx = entry.key;
                        final txt = entry.value;
                        return Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          color: corCardFundo,
                          child: ListTile(
                            dense: true,
                            title: Text(txt, style: const TextStyle(fontSize: 12.5, color: corTextoClaro, fontWeight: FontWeight.w600)),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.edit, size: 16, color: corCianoSuave),
                                  onPressed: () => _abrirDialogItemPeca(
                                    parentCtx: ctx,
                                    itemEdit: txt,
                                    onSalvar: (ed) => setD(() => itensPecas[idx] = ed),
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.delete, size: 16, color: Colors.redAccent),
                                  onPressed: () => setD(() => itensPecas.removeAt(idx)),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    const SizedBox(height: 12),
                    TextField(
                      controller: obsTecC,
                      minLines: 2,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: 'Observações / Laudo da Última Etapa',
                        alignLabelWithHint: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (listaTec.isNotEmpty)
                      DropdownButtonFormField<String>(
                        value: listaTec.any((t) => t.usuario.trim().toLowerCase() == tecSel) ? tecSel : listaTec.first.usuario.trim().toLowerCase(),
                        dropdownColor: const Color(0xFF142030),
                        decoration: const InputDecoration(labelText: 'Funcionário Designado', isDense: true),
                        items: listaTec
                            .map((t) => DropdownMenuItem(
                                  value: t.usuario.trim().toLowerCase(),
                                  child: Text(t.nome, style: const TextStyle(fontSize: 12)),
                                ))
                            .toList(),
                        onChanged: (v) => setD(() => tecSel = v ?? tecSel),
                      ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      value: prioSel,
                      dropdownColor: const Color(0xFF142030),
                      decoration: const InputDecoration(labelText: 'Prioridade', isDense: true),
                      items: const [
                        DropdownMenuItem(value: 'Normal', child: Text('Normal', style: TextStyle(fontSize: 12))),
                        DropdownMenuItem(value: 'Urgente', child: Text('⚡ Urgente', style: TextStyle(color: Colors.amberAccent, fontSize: 12))),
                        DropdownMenuItem(value: 'Emergência', child: Text('🚨 Emergência', style: TextStyle(color: Colors.redAccent, fontSize: 12))),
                        DropdownMenuItem(value: 'Plantão', child: Text('🌙 Plantão', style: TextStyle(color: Colors.purpleAccent, fontSize: 12))),
                        DropdownMenuItem(value: 'Oficina', child: Text('🛠️ Oficina', style: TextStyle(color: Colors.orangeAccent, fontSize: 12))),
                        DropdownMenuItem(value: 'GARANTIA', child: Text('↩️ GARANTIA', style: TextStyle(color: Colors.redAccent, fontSize: 12))),
                      ],
                      onChanged: (v) => setD(() => prioSel = v ?? 'Normal'),
                    ),
                    const SizedBox(height: 30),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Color _corPrioridade(String prioridade) {
    switch (prioridade.toLowerCase()) {
      case 'emergência':
      case 'emergencia':
        return Colors.redAccent;
      case 'urgente':
      case 'garantia':
        return Colors.orangeAccent;
      case 'plantão':
      case 'plantao':
        return Colors.purpleAccent;
      default:
        return corCianoEletrico;
    }
  }

  Color _corStatus(String status) {
    final st = status.toLowerCase();
    if (st.contains('parcial') || st.contains('bancada + rua')) return Colors.purpleAccent;
    if (st.contains('escritório') || st.contains('escritorio')) return Colors.orangeAccent;
    if (st.contains('bancada') || st.contains('oficina')) return Colors.deepOrangeAccent;
    if (st.contains('orçamento') || st.contains('orcamento')) return Colors.amberAccent;
    if (st.contains('faturamento')) return Colors.lightBlueAccent;
    if (st == 'faturada' || st == 'concluída' || st == 'concluida') return corVerdeWhats;
    if (st == 'em andamento') return Colors.amberAccent;
    return corCianoSuave;
  }

  Widget _construirBlocoFrentesParalelas(FrentesParalelasOS frentes) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.purpleAccent.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.purpleAccent.withOpacity(0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('⚡ EXECUÇÃO SIMULTÂNEA (2 FRENTES)', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Colors.purpleAccent)),
          const SizedBox(height: 5),
          if (frentes.temFrenteBancada) ...[
            Row(
              children: [
                Icon(frentes.bancadaConcluida ? Icons.check_circle : Icons.build_circle_rounded,
                    size: 13, color: frentes.bancadaConcluida ? corVerdeWhats : Colors.orangeAccent),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    "🛠️ Bancada (${frentes.tecBancada}): ${frentes.bancadaConcluida ? 'CONCLUÍDA' : (frentes.statusBancada == 'PARCIAL' ? 'PARCIAL (${frentes.itensBancada.where((i) => i.concluido).length}/${frentes.itensBancada.length})' : 'ATIVA')}",
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: frentes.bancadaConcluida ? corVerdeWhats : Colors.orangeAccent),
                  ),
                ),
              ],
            ),
            if (frentes.escopoBancada.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 17, top: 2, bottom: 4),
                child: Text(frentes.escopoBancada, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: Colors.white70)),
              ),
          ],
          if (frentes.temFrenteRua) ...[
            Row(
              children: [
                Icon(frentes.ruaConcluida ? Icons.check_circle : Icons.directions_car_rounded,
                    size: 13, color: frentes.ruaConcluida ? corVerdeWhats : corCianoEletrico),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    "🚗 Rua (${frentes.tecRua}): ${frentes.ruaConcluida ? 'CONCLUÍDA' : (frentes.statusRua == 'PARCIAL' ? 'PARCIAL (${frentes.itensRua.where((i) => i.concluido).length}/${frentes.itensRua.length})' : (frentes.ruaAndamento ? 'EM CAMPO' : 'PENDENTE'))}",
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: frentes.ruaConcluida ? corVerdeWhats : corCianoEletrico),
                  ),
                ),
              ],
            ),
            if (frentes.escopoRua.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 17, top: 2),
                child: Text(frentes.escopoRua, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: Colors.white70)),
              ),
          ],
        ],
      ),
    );
  }

  // ============================================================================
  // TELA CHEIA RESPONSIVA DE DETALHES DA O.S. NA TORRE DE CONTROLE (APP & WEB)
  // ============================================================================
  void _modalDetalhesOSAdmin(OrdemServico os) {
    final sec = CicloOSHelper.parsearDescricao(os.descricaoProblema);
    final frentes = CicloOSHelper.parsearFrentesParalelas(os.descricaoProblema);
    final obsLimpa = CicloOSHelper.limparObservacaoTecnico(os.observacaoTecnico);

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: const Color(0xFF0B111E),
          appBar: AppBar(
            backgroundColor: corCardFundo,
            elevation: 1,
            title: Text("O.S. #${os.numeroOS} • Torre de Controle", style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: corCianoEletrico)),
            actions: [
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: _corStatus(os.status).withOpacity(0.2), borderRadius: BorderRadius.circular(6)),
                child: Text(os.status.toUpperCase(), style: TextStyle(color: _corStatus(os.status), fontSize: 11, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          body: Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 1050),
              padding: const EdgeInsets.all(16),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(os.cliente, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 19, color: corTextoClaro)),
                            const SizedBox(height: 6),
                            if (os.telefone.isNotEmpty) Text("📞 Telefone: ${os.telefone}", style: const TextStyle(fontSize: 12.5, color: corCianoSuave)),
                            if (os.endereco.isNotEmpty) Text("📍 Endereço: ${os.endereco}", style: const TextStyle(fontSize: 12, color: Colors.grey)),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                Chip(
                                  backgroundColor: const Color(0xFF142030),
                                  label: Text("Técnico: ${os.tecnicoDesignado}", style: const TextStyle(fontSize: 11, color: corTextoClaro)),
                                ),
                                Chip(
                                  backgroundColor: const Color(0xFF142030),
                                  label: Text("Prioridade: ${os.prioridade}", style: TextStyle(fontSize: 11, color: _corPrioridade(os.prioridade), fontWeight: FontWeight.bold)),
                                ),
                                Chip(
                                  backgroundColor: const Color(0xFF142030),
                                  label: Text("Abertura: ${os.dataAbertura}", style: const TextStyle(fontSize: 11, color: Colors.white70)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    if (frentes.temFrentesParalelas) ...[
                      Card(
                        color: const Color(0xFF101C2E),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text("⚡ STATUS DAS FRENTES DE EXECUÇÃO:", style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: frentes.bancadaConcluida ? corVerdeWhats.withOpacity(0.12) : Colors.orangeAccent.withOpacity(0.12),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: frentes.bancadaConcluida ? corVerdeWhats : Colors.orangeAccent),
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text("🛠️ Bancada: ${frentes.statusBancada}", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: frentes.bancadaConcluida ? corVerdeWhats : Colors.orangeAccent)),
                                          Text("Técnico: ${frentes.tecBancada.isNotEmpty ? frentes.tecBancada : '-'}", style: const TextStyle(fontSize: 10, color: Colors.white70)),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: frentes.ruaConcluida ? corVerdeWhats.withOpacity(0.12) : corCianoEletrico.withOpacity(0.12),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: frentes.ruaConcluida ? corVerdeWhats : corCianoEletrico),
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text("🚗 Rua: ${frentes.statusRua}", style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: frentes.ruaConcluida ? corVerdeWhats : corCianoEletrico)),
                                          Text("Técnico: ${frentes.tecRua.isNotEmpty ? frentes.tecRua : '-'}", style: const TextStyle(fontSize: 10, color: Colors.white70)),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],

                    if (os.equipamentos.isNotEmpty) ...[
                      SecaoEquipamentosOS(
                        equipamentos: os.equipamentos,
                        podeEditar: false,
                        exibirValores: true,
                        onAlterar: (_) async {},
                      ),
                      const SizedBox(height: 12),
                    ],

                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text("Solicitação Inicial / Parecer:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corCianoEletrico)),
                            const SizedBox(height: 6),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(color: const Color(0x33000000), borderRadius: BorderRadius.circular(8)),
                              child: Text(sec.solicitacaoInicial.isNotEmpty ? sec.solicitacaoInicial : 'Sem solicitação.', style: const TextStyle(fontSize: 12.5, color: corTextoClaro)),
                            ),
                            if (sec.itensPecas.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              const Text("Peças & Serviços do Escopo:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corCianoEletrico)),
                              const SizedBox(height: 6),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(color: const Color(0xFF142030), borderRadius: BorderRadius.circular(8)),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: sec.itensEstruturados.map((it) {
                                    return Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 2),
                                      child: Row(
                                        children: [
                                          Icon(it.concluido ? Icons.check_circle : Icons.radio_button_unchecked, size: 14, color: it.concluido ? corVerdeWhats : Colors.grey),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              it.descricao,
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: it.concluido ? corVerdeWhats : corTextoClaro,
                                                fontWeight: it.concluido ? FontWeight.bold : FontWeight.normal,
                                              ),
                                            ),
                                          ),
                                          if (it.concluido && it.dataConclusao.isNotEmpty)
                                            Text("(${it.dataConclusao})", style: const TextStyle(fontSize: 10, color: Colors.grey)),
                                        ],
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),

                    if (obsLimpa.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Card(
                        color: const Color(0xFF0E2215),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Row(
                                children: [
                                  Icon(Icons.assignment_turned_in_rounded, size: 16, color: corVerdeWhats),
                                  SizedBox(width: 6),
                                  Text("Histórico Oficial de Laudos & Devolutivas:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corVerdeWhats)),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(color: const Color(0x2625D366), borderRadius: BorderRadius.circular(8)),
                                child: Text(obsLimpa, style: const TextStyle(fontSize: 12.5, height: 1.4, color: corTextoClaro)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

    List<String> _extrairItensOrcamentoSemPreco(Map<String, dynamic>? orc) {
    if (orc == null) return [];
    final List<String> lista = [];
    if (orc['itens_lista'] != null && orc['itens_lista'] is List) {
      for (final raw in (orc['itens_lista'] as List)) {
        if (raw is Map) {
          final d = (raw['descricao'] ?? '').toString().trim();
          final q = raw['quantidade'];
          final qStr = (q is num) ? (q % 1 == 0 ? q.toInt().toString() : q.toString()) : '1';
          if (d.isNotEmpty) lista.add("${qStr}x $d");
        }
      }
    }
    if (lista.isEmpty && orc['descricao_itens'] != null) {
      final desc = orc['descricao_itens'].toString().trim();
      if (desc.isNotEmpty) {
        for (final parte in desc.split(' | ')) {
          final limpo = CicloOSHelper.ocultarValoresParaTecnico(parte).trim();
          if (limpo.isNotEmpty) lista.add(limpo);
        }
      }
    }
    return lista;
  }

  Future<void> _modalDespacharCicloOS(OrdemServico os) async {
    Map<String, dynamic>? orcVinculado;
    try {
      final orcs = await ServicoOrcamentosSalvos.carregar();
      for (final o in orcs) {
        final idOrig = (o['id_os_origem'] ?? '').toString().trim();
        final nOrig = (o['numero_os_origem'] ?? '').toString().trim().toLowerCase();
        final nOS = os.numeroOS.trim().toLowerCase();
        if ((os.id != null && idOrig.isNotEmpty && idOrig == os.id.toString()) ||
            (nOrig.isNotEmpty && (nOrig == nOS || nOS.contains(nOrig)))) {
          orcVinculado = o;
          break;
        }
      }
    } catch (_) {}

    if (!mounted) return;

    final secAtual = CicloOSHelper.parsearDescricao(os.descricaoProblema);
    final frentesAtual = CicloOSHelper.parsearFrentesParalelas(os.descricaoProblema);
    final List<String> itensOrcSemPreco = _extrairItensOrcamentoSemPreco(orcVinculado);
    final List<String> itensTriagem = itensOrcSemPreco.isNotEmpty ? itensOrcSemPreco : secAtual.itensPecas;
    final Set<int> itensSelecionados = Set<int>.from(List.generate(itensTriagem.length, (i) => i));

    // Estado para despacho simultâneo (Bancada + Rua)
    final Set<int> itensBancadaSel = {};
    final Set<int> itensRuaSel = Set<int>.from(List.generate(itensTriagem.length, (i) => i));
    bool ruaEditadaManual = false;

    final double valorOrc = (orcVinculado?['valor_total'] is num) ? (orcVinculado!['valor_total'] as num).toDouble() : 0.0;
    final String descOrcIntegral = (orcVinculado?['descricao_itens'] ?? '').toString().trim();

    final listaTec = _tecnicosDeCampo.isNotEmpty ? _tecnicosDeCampo : _tecnicos;
    final motivoC = TextEditingController();
    final instrBancadaC = TextEditingController();
    final instrRuaC = TextEditingController();

    String destinoEscolhido = os.status.toLowerCase() == 'faturada' ? 'Garantia' : 'Bancada';
    String subDestinoGarantia = 'Bancada';
    String prioridadeRua = (os.prioridade == 'Oficina' || os.prioridade == 'GARANTIA') ? 'Normal' : os.prioridade;
    if (!['Normal', 'Urgente', 'Emergência', 'Plantão'].contains(prioridadeRua)) {
      prioridadeRua = 'Normal';
    }

    String tecnicoSel = os.tecnicoDesignado.trim().toLowerCase();
    if (listaTec.isNotEmpty && !listaTec.any((t) => t.usuario.trim().toLowerCase() == tecnicoSel)) {
      final match = listaTec.where((t) => t.nome.trim().toLowerCase() == tecnicoSel).firstOrNull;
      tecnicoSel = (match ?? listaTec.first).usuario.trim().toLowerCase();
    }
    String tecBancadaSel = frentesAtual.tecBancada.isNotEmpty && listaTec.any((t) => t.usuario.trim().toLowerCase() == frentesAtual.tecBancada)
        ? frentesAtual.tecBancada
        : tecnicoSel;
    String tecRuaSel = frentesAtual.tecRua.isNotEmpty && listaTec.any((t) => t.usuario.trim().toLowerCase() == frentesAtual.tecRua)
        ? frentesAtual.tecRua
        : tecnicoSel;

    bool enviando = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final bool ehParalelo = destinoEscolhido == 'Paralelo';
          final bool precisaTecnicoUnico = destinoEscolhido == 'Bancada' || destinoEscolhido == 'Rua' || destinoEscolhido == 'Garantia';
          final bool ehEtapaRua = destinoEscolhido == 'Rua' || (destinoEscolhido == 'Garantia' && subDestinoGarantia == 'Rua');
          final bool ehEtapaBancada = destinoEscolhido == 'Bancada' || (destinoEscolhido == 'Garantia' && subDestinoGarantia == 'Bancada');

          return AlertDialog(
            backgroundColor: corCardFundo,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: ehParalelo ? Colors.purpleAccent : Colors.amberAccent, width: 1.5),
            ),
            title: const Row(
              children: [
                Icon(Icons.alt_route_rounded, color: Colors.amberAccent, size: 24),
                SizedBox(width: 8),
                Expanded(
                  child: Text('Gerir Ciclo • Despachar O.S.', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white)),
                ),
              ],
            ),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text("O.S. #${os.numeroOS} • ${os.cliente}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: corCianoSuave)),
                    if (orcVinculado != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          "📋 Orçamento vinculado (${orcVinculado['status'] ?? 'Salvo'}) • Total integral: R\$ ${valorOrc.toStringAsFixed(2)}",
                          style: const TextStyle(color: corVerdeWhats, fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ),
                    const SizedBox(height: 12),
                    const Text('1. ESCOLHA O PRÓXIMO DESTINO:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: corCianoEletrico)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text('🛠️ Bancada', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          selected: destinoEscolhido == 'Bancada',
                          selectedColor: Colors.orangeAccent,
                          onSelected: (_) => setD(() => destinoEscolhido = 'Bancada'),
                        ),
                        ChoiceChip(
                          label: const Text('🚗 Rua / Campo', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          selected: destinoEscolhido == 'Rua',
                          selectedColor: corCianoEletrico,
                          onSelected: (_) => setD(() => destinoEscolhido = 'Rua'),
                        ),
                        ChoiceChip(
                          label: const Text('⚡ Bancada + Rua (Simultâneo)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          selected: ehParalelo,
                          selectedColor: Colors.purpleAccent,
                          onSelected: (_) => setD(() => destinoEscolhido = 'Paralelo'),
                        ),
                        ChoiceChip(
                          label: const Text('📋 Orçamento (Correção/Edição)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          selected: destinoEscolhido == 'Orcamento',
                          selectedColor: Colors.amberAccent,
                          onSelected: (_) => setD(() => destinoEscolhido = 'Orcamento'),
                        ),
                        ChoiceChip(
                          label: const Text('💰 Faturamento Direto', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          selected: destinoEscolhido == 'Faturamento',
                          selectedColor: corVerdeWhats,
                          onSelected: (_) => setD(() => destinoEscolhido = 'Faturamento'),
                        ),
                        ChoiceChip(
                          label: const Text('↩️ Garantia / Retrabalho', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          selected: destinoEscolhido == 'Garantia',
                          selectedColor: Colors.redAccent,
                          onSelected: (_) => setD(() => destinoEscolhido = 'Garantia'),
                        ),
                      ],
                    ),

                    // MODO SIMULTÂNEO: BANCADA + RUA
                    if (ehParalelo) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.orangeAccent.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.orangeAccent.withOpacity(0.45)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('🛠️ FRENTE 1: BANCADA / OFICINA', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: Colors.orangeAccent)),
                            const SizedBox(height: 6),
                            if (listaTec.isNotEmpty)
                              DropdownButtonFormField<String>(
                                value: listaTec.any((t) => t.usuario.trim().toLowerCase() == tecBancadaSel) ? tecBancadaSel : listaTec.first.usuario.trim().toLowerCase(),
                                dropdownColor: const Color(0xFF142030),
                                decoration: const InputDecoration(labelText: 'Técnico da Bancada', isDense: true),
                                items: listaTec.map((t) => DropdownMenuItem(value: t.usuario.trim().toLowerCase(), child: Text(t.nome, style: const TextStyle(fontSize: 12)))).toList(),
                                onChanged: (v) => setD(() => tecBancadaSel = v ?? tecBancadaSel),
                              ),
                            if (itensTriagem.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              const Text('Itens da Bancada (sem R\$):', style: TextStyle(fontSize: 10.5, color: Colors.orangeAccent, fontWeight: FontWeight.bold)),
                              Container(
                                constraints: const BoxConstraints(maxHeight: 110),
                                child: ListView.builder(
                                  shrinkWrap: true,
                                  itemCount: itensTriagem.length,
                                  itemBuilder: (_, idx) => CheckboxListTile(
                                    dense: true,
                                    activeColor: Colors.orangeAccent,
                                    checkColor: Colors.black,
                                    value: itensBancadaSel.contains(idx),
                                    title: Text(itensTriagem[idx], style: const TextStyle(fontSize: 11, color: corTextoClaro)),
                                    onChanged: (v) => setD(() {
                                      if (v == true) {
                                        itensBancadaSel.add(idx);
                                        if (!ruaEditadaManual) itensRuaSel.remove(idx);
                                      } else {
                                        itensBancadaSel.remove(idx);
                                        if (!ruaEditadaManual) itensRuaSel.add(idx);
                                      }
                                    }),
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 6),
                            TextField(
                              controller: instrBancadaC,
                              minLines: 2,
                              maxLines: 3,
                              decoration: const InputDecoration(labelText: 'Instruções da Bancada', hintText: 'Ex: Revisar bomba, trocar selo e rolamentos...', isDense: true),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: corCianoEletrico.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: corCianoEletrico.withOpacity(0.45)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('🚗 FRENTE 2: RUA / CAMPO', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: corCianoEletrico)),
                            const SizedBox(height: 6),
                            if (listaTec.isNotEmpty)
                              DropdownButtonFormField<String>(
                                value: listaTec.any((t) => t.usuario.trim().toLowerCase() == tecRuaSel) ? tecRuaSel : listaTec.first.usuario.trim().toLowerCase(),
                                dropdownColor: const Color(0xFF142030),
                                decoration: const InputDecoration(labelText: 'Técnico da Rua', isDense: true),
                                items: listaTec.map((t) => DropdownMenuItem(value: t.usuario.trim().toLowerCase(), child: Text(t.nome, style: const TextStyle(fontSize: 12)))).toList(),
                                onChanged: (v) => setD(() => tecRuaSel = v ?? tecRuaSel),
                              ),
                            const SizedBox(height: 6),
                            DropdownButtonFormField<String>(
                              value: prioridadeRua,
                              dropdownColor: const Color(0xFF142030),
                              decoration: const InputDecoration(labelText: 'Prioridade na Rua', isDense: true),
                              items: const [
                                DropdownMenuItem(value: 'Normal', child: Text('Normal', style: TextStyle(fontSize: 12))),
                                DropdownMenuItem(value: 'Urgente', child: Text('⚡ Urgente', style: TextStyle(color: Colors.amberAccent, fontSize: 12))),
                                DropdownMenuItem(value: 'Emergência', child: Text('🚨 Emergência', style: TextStyle(color: Colors.redAccent, fontSize: 12))),
                                DropdownMenuItem(value: 'Plantão', child: Text('🌙 Plantão', style: TextStyle(color: Colors.purpleAccent, fontSize: 12))),
                              ],
                              onChanged: (v) => setD(() => prioridadeRua = v ?? 'Normal'),
                            ),
                            if (itensTriagem.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              const Text('Itens da Rua (sem R\$):', style: TextStyle(fontSize: 10.5, color: corCianoEletrico, fontWeight: FontWeight.bold)),
                              Container(
                                constraints: const BoxConstraints(maxHeight: 110),
                                child: ListView.builder(
                                  shrinkWrap: true,
                                  itemCount: itensTriagem.length,
                                  itemBuilder: (_, idx) => CheckboxListTile(
                                    dense: true,
                                    activeColor: corCianoEletrico,
                                    checkColor: Colors.black,
                                    value: itensRuaSel.contains(idx),
                                    title: Text(itensTriagem[idx], style: const TextStyle(fontSize: 11, color: corTextoClaro)),
                                    onChanged: (v) => setD(() {
                                      ruaEditadaManual = true;
                                      if (v == true) {
                                        itensRuaSel.add(idx);
                                      } else {
                                        itensRuaSel.remove(idx);
                                      }
                                    }),
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 6),
                            TextField(
                              controller: instrRuaC,
                              minLines: 2,
                              maxLines: 3,
                              decoration: const InputDecoration(labelText: 'Instruções da Rua', hintText: 'Ex: Instalar quadro/boia no condomínio...', isDense: true),
                            ),
                          ],
                        ),
                      ),
                    ] else ...[
                      if (destinoEscolhido == 'Garantia') ...[
                        const SizedBox(height: 10),
                        const Text('Executar Garantia/Retrabalho em:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: Colors.redAccent)),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          children: [
                            ChoiceChip(
                              label: const Text('🛠️ Bancada', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                              selected: subDestinoGarantia == 'Bancada',
                              selectedColor: Colors.orangeAccent,
                              onSelected: (_) => setD(() => subDestinoGarantia = 'Bancada'),
                            ),
                            ChoiceChip(
                              label: const Text('🚗 Rua', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                              selected: subDestinoGarantia == 'Rua',
                              selectedColor: corCianoEletrico,
                              onSelected: (_) => setD(() => subDestinoGarantia = 'Rua'),
                            ),
                          ],
                        ),
                      ],
                      if (precisaTecnicoUnico && itensTriagem.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                ehEtapaBancada
                                    ? '2. TRIAGEM DE ESCOPO (O QUE É DA BANCADA):'
                                    : '2. TRIAGEM DE ESCOPO (O QUE É DA RUA):',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 10.5, color: corCianoEletrico),
                              ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: EdgeInsets.zero),
                              onPressed: () {
                                setD(() {
                                  if (itensSelecionados.length == itensTriagem.length) {
                                    itensSelecionados.clear();
                                  } else {
                                    itensSelecionados.addAll(List.generate(itensTriagem.length, (i) => i));
                                  }
                                });
                              },
                              child: Text(
                                itensSelecionados.length == itensTriagem.length ? 'Desmarcar' : 'Todos',
                                style: const TextStyle(fontSize: 10.5, color: corCianoSuave),
                              ),
                            ),
                          ],
                        ),
                        const Text(
                          '🔒 Sem R\$. O técnico verá apenas o marcado abaixo; o Faturamento receberá tudo na íntegra.',
                          style: TextStyle(color: Colors.grey, fontSize: 10),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          constraints: const BoxConstraints(maxHeight: 140),
                          decoration: BoxDecoration(color: const Color(0xFF142030), borderRadius: BorderRadius.circular(8)),
                          child: ListView.builder(
                            shrinkWrap: true,
                            itemCount: itensTriagem.length,
                            itemBuilder: (_, idx) {
                              final checked = itensSelecionados.contains(idx);
                              return CheckboxListTile(
                                dense: true,
                                activeColor: corCianoEletrico,
                                checkColor: Colors.black,
                                value: checked,
                                title: Text(itensTriagem[idx], style: const TextStyle(fontSize: 11.5, color: corTextoClaro)),
                                onChanged: (v) => setD(() {
                                  if (v == true) {
                                    itensSelecionados.add(idx);
                                  } else {
                                    itensSelecionados.remove(idx);
                                  }
                                }),
                              );
                            },
                          ),
                        ),
                      ],
                      if (precisaTecnicoUnico && listaTec.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        const Text('FUNCIONÁRIO DESIGNADO:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: corTextoClaro)),
                        const SizedBox(height: 4),
                        DropdownButtonFormField<String>(
                          value: listaTec.any((t) => t.usuario.trim().toLowerCase() == tecnicoSel) ? tecnicoSel : listaTec.first.usuario.trim().toLowerCase(),
                          dropdownColor: const Color(0xFF142030),
                          decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
                          items: listaTec
                              .map((t) => DropdownMenuItem(
                                    value: t.usuario.trim().toLowerCase(),
                                    child: Text(t.nome, style: const TextStyle(fontSize: 12)),
                                  ))
                              .toList(),
                          onChanged: (v) => setD(() => tecnicoSel = v ?? tecnicoSel),
                        ),
                      ],
                      if (ehEtapaRua) ...[
                        const SizedBox(height: 10),
                        const Text('PRIORIDADE NA RUA:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: corTextoClaro)),
                        const SizedBox(height: 4),
                        DropdownButtonFormField<String>(
                          value: prioridadeRua,
                          dropdownColor: const Color(0xFF142030),
                          decoration: const InputDecoration(isDense: true, contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
                          items: const [
                            DropdownMenuItem(value: 'Normal', child: Text('Normal', style: TextStyle(fontSize: 12))),
                            DropdownMenuItem(value: 'Urgente', child: Text('⚡ Urgente', style: TextStyle(color: Colors.amberAccent, fontSize: 12))),
                            DropdownMenuItem(value: 'Emergência', child: Text('🚨 Emergência', style: TextStyle(color: Colors.redAccent, fontSize: 12))),
                            DropdownMenuItem(value: 'Plantão', child: Text('🌙 Plantão', style: TextStyle(color: Colors.purpleAccent, fontSize: 12))),
                          ],
                          onChanged: (v) => setD(() => prioridadeRua = v ?? 'Normal'),
                        ),
                      ],
                      const SizedBox(height: 10),
                      TextField(
                        controller: motivoC,
                        minLines: 2,
                        maxLines: 4,
                        decoration: InputDecoration(
                          labelText: 'Instruções para esta etapa *',
                          hintText: destinoEscolhido == 'Orcamento'
                              ? 'Ex: Corrigir valor da mão de obra, incluir rolamento 6205...'
                              : (destinoEscolhido == 'Faturamento'
                                  ? 'Ex: Liberado para NF/Recibo conforme orçamento...'
                                  : 'Explique exatamente o que o técnico deve executar...'),
                          alignLabelWithHint: true,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: ehParalelo ? Colors.purpleAccent : Colors.amberAccent, foregroundColor: ehParalelo ? Colors.white : Colors.black),
                icon: enviando
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2))
                    : const Icon(Icons.check_circle_rounded, size: 16),
                label: Text(ehParalelo ? 'Despachar 2 Frentes' : 'Confirmar Despacho', style: const TextStyle(fontWeight: FontWeight.bold)),
                onPressed: enviando
                    ? null
                    : () async {
                        if (ehParalelo) {
                          final List<String> itensB = itensBancadaSel.where((i) => i >= 0 && i < itensTriagem.length).map((i) => itensTriagem[i]).toList();
                          final List<String> itensR = itensRuaSel.where((i) => i >= 0 && i < itensTriagem.length).map((i) => itensTriagem[i]).toList();
                          final iB = instrBancadaC.text.trim().isNotEmpty
                              ? instrBancadaC.text.trim()
                              : (itensB.isNotEmpty ? 'Executar itens da bancada' : '');
                          final iR = instrRuaC.text.trim().isNotEmpty
                              ? instrRuaC.text.trim()
                              : (itensR.isNotEmpty ? 'Executar itens da rua' : '');

                          if (iB.isEmpty || iR.isEmpty) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Defina itens ou instruções para AMBAS as frentes (Bancada e Rua)!')),
                            );
                            return;
                          }

                          setD(() => enviando = true);
                          try {
                            final descParalela = CicloOSHelper.montarDescricaoParalela(
                              descricaoAtual: os.descricaoProblema,
                              tecBancada: tecBancadaSel,
                              itensBancada: itensB,
                              instrucoesBancada: iB,
                              tecRua: tecRuaSel,
                              prioridadeRua: prioridadeRua,
                              itensRua: itensR,
                              instrucoesRua: iR,
                            );

                            await ServicoOS.atualizarCicloOS(
                              id: os.id,
                              numeroOS: os.numeroOS,
                              novoStatus: CicloOSStatus.emExecucaoParalela,
                              prioridade: prioridadeRua,
                              tecnicoDesignado: tecRuaSel,
                              descricaoProblema: descParalela,
                              visualizadoPeloTecnico: false,
                            );

                            try {
                              await ServicoNotificacaoOneSignal.enviarNotificacaoOficina(
                                tecnicoLogin: tecBancadaSel,
                                numeroOS: os.numeroOS,
                                cliente: os.cliente,
                              );
                              await ServicoNotificacaoOneSignal.enviarNotificacaoOS(
                                tecnicoLogin: tecRuaSel,
                                numeroOS: os.numeroOS,
                                cliente: os.cliente,
                                categoria: prioridadeRua,
                              );
                            } catch (_) {}

                            if (ctx.mounted) Navigator.pop(ctx);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(backgroundColor: Colors.purple, content: Text('⚡ O.S. #${os.numeroOS} despachada simultaneamente para Bancada ($tecBancadaSel) e Rua ($tecRuaSel)!')),
                              );
                            }
                          } catch (e) {
                            if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro: $e')));
                          } finally {
                            if (ctx.mounted) setD(() => enviando = false);
                          }
                          return;
                        }

                        final motivo = motivoC.text.trim();
                        if (motivo.isEmpty) {
                          ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Preencha as instruções!')));
                          return;
                        }

                        // VERIFICACAO DE PENDENCIAS NO FATURAMENTO (O.S. concluida vai direto; se houver frente parcial/ativa, Torre decide)
                        if (destinoEscolhido == 'Faturamento') {
                          final frentes = CicloOSHelper.parsearFrentesParalelas(os.descricaoProblema);
                          final sec = CicloOSHelper.parsearDescricao(os.descricaoProblema);
                          final stLow = os.status.trim().toLowerCase();
                          final bool jaRetornouConcluidaTorre = stLow.contains('escritório') ||
                              stLow.contains('escritorio') ||
                              stLow == 'concluída' ||
                              stLow == 'concluida' ||
                              stLow.contains('orçamento') ||
                              stLow.contains('orcamento') ||
                              stLow.contains('faturamento');

                          final bool pendBancada = frentes.temFrenteBancada && (frentes.bancadaAtiva || frentes.itensBancada.any((i) => !i.concluido));
                          final bool pendRua = frentes.temFrenteRua && (frentes.ruaAtiva || frentes.itensRua.any((i) => !i.concluido));
                          final bool pendSimplesNaoConcluida = !frentes.temFrentesParalelas &&
                              !jaRetornouConcluidaTorre &&
                              sec.itensEstruturados.isNotEmpty &&
                              sec.itensEstruturados.any((i) => !i.concluido);

                          if (pendBancada || pendRua || pendSimplesNaoConcluida) {
                            final List<String> pendencias = [];
                            if (pendBancada) {
                              final c = frentes.itensBancada.where((i) => i.concluido).length;
                              pendencias.add('Bancada/Oficina ($c/${frentes.itensBancada.length} itens)');
                            }
                            if (pendRua) {
                              final c = frentes.itensRua.where((i) => i.concluido).length;
                              pendencias.add('Rua/Campo ($c/${frentes.itensRua.length} itens)');
                            }
                            if (pendSimplesNaoConcluida) {
                              pendencias.add('Em execução (${sec.totalConcluidos}/${sec.totalItens} itens marcados)');
                            }

                            final confFat = await showDialog<bool>(
                              context: ctx,
                              builder: (c2) => AlertDialog(
                                backgroundColor: corCardFundo,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Colors.amberAccent, width: 1.8)),
                                title: const Row(
                                  children: [
                                    Icon(Icons.warning_amber_rounded, color: Colors.amberAccent, size: 26),
                                    SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Atenção: Pendência Sinalizada',
                                        style: TextStyle(color: Colors.amberAccent, fontSize: 15.5, fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                  ],
                                ),
                                content: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Esta O.S. possui frentes/itens ainda sinalizados como pendentes:',
                                      style: TextStyle(color: corTextoClaro, fontSize: 12.5),
                                    ),
                                    const SizedBox(height: 10),
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(color: Colors.amberAccent.withOpacity(0.12), borderRadius: BorderRadius.circular(8)),
                                      child: Text(
                                        pendencias.join('\n• '),
                                        style: const TextStyle(color: Colors.amberAccent, fontSize: 12, fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    const Text(
                                      'Se já estiver tudo certo para faturar, você pode liberar o envio pela Torre normalmente.',
                                      style: TextStyle(color: Colors.white70, fontSize: 11),
                                    ),
                                  ],
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(c2, false),
                                    child: const Text('Aguardar Conclusão', style: TextStyle(color: Colors.grey)),
                                  ),
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white),
                                    icon: const Icon(Icons.check_circle_rounded, size: 16),
                                    label: const Text('Liberar e Enviar p/ Faturamento', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5)),
                                    onPressed: () => Navigator.pop(c2, true),
                                  ),
                                ],
                              ),
                            );
                            if (confFat != true) return;
                          }
                        }

                        setD(() => enviando = true);
                        try {
                          String novoStatus = CicloOSStatus.pendenteRua;
                          String novaPrioridade = os.prioridade;
                          String descAtualizada = os.descricaoProblema;
                          String obsTexto = os.observacaoTecnico ?? '';

                          final List<String> itensMarcados = [];
                          for (final idx in itensSelecionados) {
                            if (idx >= 0 && idx < itensTriagem.length) {
                              itensMarcados.add(itensTriagem[idx]);
                            }
                          }

                          if (destinoEscolhido == 'Bancada') {
                            novoStatus = CicloOSStatus.emBancada;
                            novaPrioridade = 'Oficina';
                            descAtualizada = CicloOSHelper.montarDescricaoDespacho(
                              descricaoAtual: os.descricaoProblema,
                              etapaTitulo: 'BANCADA / OFICINA',
                              instrucoes: motivo,
                              itensEscopoSemValor: itensMarcados,
                            );
                          } else if (destinoEscolhido == 'Rua') {
                            novoStatus = CicloOSStatus.pendenteRua;
                            novaPrioridade = prioridadeRua;
                            descAtualizada = CicloOSHelper.montarDescricaoDespacho(
                              descricaoAtual: os.descricaoProblema,
                              etapaTitulo: 'RUA / CAMPO',
                              instrucoes: motivo,
                              itensEscopoSemValor: itensMarcados,
                            );
                          } else if (destinoEscolhido == 'Garantia') {
                            final bool vaiBancada = subDestinoGarantia == 'Bancada';
                            novoStatus = vaiBancada ? CicloOSStatus.emBancada : CicloOSStatus.pendenteRua;
                            novaPrioridade = 'GARANTIA';
                            descAtualizada = CicloOSHelper.montarDescricaoDespacho(
                              descricaoAtual: os.descricaoProblema,
                              etapaTitulo: vaiBancada ? 'GARANTIA - BANCADA' : 'GARANTIA - RUA',
                              instrucoes: motivo,
                              itensEscopoSemValor: itensMarcados,
                            );
                          } else if (destinoEscolhido == 'Orcamento') {
                            novoStatus = CicloOSStatus.aguardandoOrcamento;
                            novaPrioridade = os.prioridade == 'Oficina' ? 'Normal' : os.prioridade;
                            obsTexto = "[CORREÇÃO DE ORÇAMENTO]: $motivo";
                            descAtualizada = CicloOSHelper.montarDescricaoDespacho(
                              descricaoAtual: os.descricaoProblema,
                              etapaTitulo: 'ORÇAMENTO (EDIÇÃO/CORREÇÃO)',
                              instrucoes: motivo,
                            );
                            if (orcVinculado != null) {
                              orcVinculado['status'] = 'Aguardando Correção';
                              await ServicoOrcamentosSalvos.salvarOuAtualizar(orcVinculado);
                            }
                          } else if (destinoEscolhido == 'Faturamento') {
                            novoStatus = CicloOSStatus.aguardandoFaturamento;
                            descAtualizada = CicloOSHelper.montarDescricaoEstruturada(
                              solicitacaoInicial: secAtual.solicitacaoInicial,
                              itensPecas: secAtual.itensPecas,
                              etapaTitulo: 'FATURAMENTO',
                              etapaCorpo: motivo,
                            );
                            final descBase = descOrcIntegral.isNotEmpty
                                ? "[${os.numeroOS}] $descOrcIntegral\n[Obs. Torre: $motivo]"
                                : "[${os.numeroOS}] ${secAtual.solicitacaoInicial}${secAtual.itensPecas.isNotEmpty ? ' | ${secAtual.itensPecas.join(' | ')}' : ''}\n${os.observacaoTecnico ?? ''}\n[Obs. Torre: $motivo]".trim();

                            final existentes = await supabase
                                .from('servicos')
                                .select('id, status')
                                .ilike('descricao', '%${os.numeroOS}%')
                                .limit(1);

                            if (existentes.isNotEmpty && existentes.first['id'] != null) {
                              final stSrv = (existentes.first['status'] ?? '').toString().toLowerCase();
                              if (!stSrv.contains('faturad') && !stSrv.contains('quitad')) {
                                await supabase.from('servicos').update({
                                  'cliente': os.cliente,
                                  'telefone': os.telefone,
                                  'endereco': os.endereco,
                                  'descricao': descBase,
                                  'quantidade': 1,
                                  'valor_unitario': valorOrc,
                                  'status': 'Pendente',
                                  'tecnico': tecnicoSel,
                                }).eq('id', existentes.first['id']);
                              }
                            } else {
                              await supabase.from('servicos').insert({
                                'cliente': os.cliente,
                                'telefone': os.telefone,
                                'endereco': os.endereco,
                                'descricao': descBase,
                                'quantidade': 1,
                                'valor_unitario': valorOrc,
                                'status': 'Pendente',
                                'tecnico': tecnicoSel,
                                'data': DateFormat('dd/MM/yyyy').format(DateTime.now()),
                              });
                            }
                          }

                          await ServicoOS.atualizarCicloOS(
                            id: os.id,
                            numeroOS: os.numeroOS,
                            novoStatus: novoStatus,
                            prioridade: novaPrioridade,
                            tecnicoDesignado: precisaTecnicoUnico ? tecnicoSel : os.tecnicoDesignado,
                            descricaoProblema: CicloOSHelper.preservarTagsOcultas(os.descricaoProblema, descAtualizada),
                            observacaoTecnico: destinoEscolhido == 'Orcamento' ? obsTexto : null,
                            visualizadoPeloTecnico: false,
                          );

                          try {
                            if (ehEtapaBancada) {
                              await ServicoNotificacaoOneSignal.enviarNotificacaoOficina(
                                tecnicoLogin: tecnicoSel,
                                numeroOS: os.numeroOS,
                                cliente: os.cliente,
                              );
                            } else if (ehEtapaRua) {
                              await ServicoNotificacaoOneSignal.enviarNotificacaoOS(
                                tecnicoLogin: tecnicoSel,
                                numeroOS: os.numeroOS,
                                cliente: os.cliente,
                                categoria: novaPrioridade,
                              );
                            }
                          } catch (_) {}

                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(backgroundColor: Colors.green, content: Text('🚀 O.S. #${os.numeroOS} despachada para $destinoEscolhido!')),
                            );
                          }
                        } catch (e) {
                          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro: $e')));
                        } finally {
                          if (ctx.mounted) setD(() => enviando = false);
                        }
                      },
              ),
            ],
          );
        },
      ),
    );
  }

  void _confirmarExcluirOS(dynamic id) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        title: const Text('Excluir O.S.?', style: TextStyle(color: Colors.redAccent)),
        content: const Text('Deseja realmente apagar esta O.S.?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            child: const Text('Sim, Excluir'),
            onPressed: () async {
              try {
                await Supabase.instance.client.from('ordens_servico').delete().eq('id', id);
              } catch (_) {}
              if (ctx.mounted) Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
  }

  Future<void> _gerarDocOS(OrdemServico os, String acao) async {
    try {
      final clienteObj = DadosCliente(
        nome: os.cliente,
        telefone: os.telefone,
        endereco: os.endereco,
      );

      final relatorioTec = (os.observacaoTecnico != null && os.observacaoTecnico!.isNotEmpty)
          ? '\n\nRelatório de Execução:\n${os.observacaoTecnico}'
          : '';

      final f = await PdfEngine.apenasGerarPdf(
        tipoDoc: 'ORDEM DE SERVIÇO',
        cliente: clienteObj,
        destaque: 'ORDEM DE SERVIÇO - ${os.numeroOS}',
        equipamentos: os.equipamentos,
        itens: [
          ItemServico(
            descricao: '${os.descricaoProblema}$relatorioTec',
            quantidade: 1,
            valorUnitario: 0.0,
          ),
        ],
        obs: 'Prioridade: ${os.prioridade.toUpperCase()} | Técnico: ${os.tecnicoDesignado} | Aberta em: ${os.dataAbertura}',
      );

      if (acao == 'imprimir') {
        await Share.shareXFiles([XFile(f.path)], text: 'Imprimir O.S. ${os.numeroOS}');
      } else if (acao == 'whats') {
        await Share.shareXFiles(
          [XFile(f.path)],
          text: 'Olá! Segue O.S. *${os.numeroOS}* - ${os.cliente}\nPrioridade: ${os.prioridade} | Status: ${os.status}',
        );
      } else {
        await Share.shareXFiles([XFile(f.path)], text: 'O.S. ${os.numeroOS} - ${os.cliente}');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro O.S.: $e')));
      }
    }
  }

  bool _pertenceAoFiltro(OrdemServico os, String filtro) {
    final st = os.status.trim().toLowerCase();
    if (st == 'cancelada' || st.contains('exclu')) return false;
    final frentes = CicloOSHelper.parsearFrentesParalelas(os.descricaoProblema);

    switch (filtro) {
      case 'A Decidir':
        return st.contains('escritório') ||
            st.contains('escritorio') ||
            st == 'concluída' ||
            st == 'concluida' ||
            _programadaLiberadaD1(os);
      case 'Programadas':
        return _ehOSProgramada(os) && st != 'faturada' && st != 'faturado';
      case 'Parcial':
        return st == 'executado parcial' || st.contains('parcial');
      case 'Bancada':
        return st == 'em reparo de bancada' ||
            st.contains('bancada') && !st.contains('+') ||
            st.contains('oficina') ||
            frentes.bancadaAtiva;
      case 'Rua':
        if (_ehOSProgramada(os) && st == 'pendente') return false;
        return ((st == 'pendente' || st == 'em andamento') && !st.contains('bancada') && !st.contains('oficina')) ||
            frentes.ruaAtiva;
      case 'OrcFat':
        return st.contains('orçamento') || st.contains('orcamento') || st.contains('faturamento');
      case 'Faturada':
        return st == 'faturada' || st == 'faturado';
      case 'Todas':
      default:
        return true;
    }
  }

    @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          BannerOSPrime(
            subtituloTela: 'Gerir Ciclo de O.S.',
            exibirBotaoVoltar: true,
            acaoDireita: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Pesquisar O.S.',
                  icon: Icon(_mostrarBusca ? Icons.search_off : Icons.search, color: corCianoEletrico, size: 22),
                  onPressed: () => setState(() {
                    _mostrarBusca = !_mostrarBusca;
                    if (!_mostrarBusca) _filtroPesquisa = '';
                  }),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: corVerdeWhats,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 16),
                  label: const Text('Nova O.S.', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                  onPressed: _modalCriarNovaOS,
                ),
              ],
            ),
          ),
          if (_mostrarBusca)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: TextField(
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Pesquisar cliente, O.S., técnico...',
                  prefixIcon: Icon(Icons.search, color: corCianoEletrico, size: 16),
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
                onChanged: (v) => setState(() => _filtroPesquisa = v.toLowerCase()),
              ),
            ),
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: _stream,
              builder: (context, snap) {
                final todos = (snap.data ?? []).map((m) => OrdemServico.fromMap(m)).toList();
                final programadasLiberadasD1 = todos.where(_programadaLiberadaD1).toList();
                if (programadasLiberadasD1.isNotEmpty) {
                  _dispararAlertaProgramadasD1(programadasLiberadasD1);
                }

                final tabs = [
                  {'id': 'A Decidir', 'label': '🎯 A Decidir', 'cor': Colors.orangeAccent},
                  {'id': 'Programadas', 'label': '📅 Programadas', 'cor': Colors.tealAccent},
                  {'id': 'Rua', 'label': '🚗 Rua', 'cor': corCianoEletrico},
                  {'id': 'Bancada', 'label': '🛠️ Bancada', 'cor': Colors.deepOrangeAccent},
                  {'id': 'Parcial', 'label': '⏳ Parcial', 'cor': Colors.purpleAccent},
                  {'id': 'OrcFat', 'label': '📋 Orç/Fat', 'cor': Colors.amberAccent},
                  {'id': 'Faturada', 'label': '✅ Faturadas', 'cor': corVerdeWhats},
                  {'id': 'Todas', 'label': 'Todas', 'cor': corCianoSuave},
                ];

                final filtrados = todos.where((os) {
                  if (!_pertenceAoFiltro(os, _filtroStatus)) return false;
                  if (_filtroPesquisa.isEmpty) return true;
                  final c = os.cliente.toLowerCase();
                  final numOS = os.numeroOS.toLowerCase();
                  final tec = os.tecnicoDesignado.toLowerCase();
                  return c.contains(_filtroPesquisa) || numOS.contains(_filtroPesquisa) || tec.contains(_filtroPesquisa);
                }).toList();

                return Column(
                  children: [
                    if (programadasLiberadasD1.isNotEmpty)
                      InkWell(
                        onTap: () => setState(() => _filtroStatus = 'A Decidir'),
                        child: Container(
                          width: double.infinity,
                          margin: const EdgeInsets.fromLTRB(10, 6, 10, 0),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.tealAccent.withOpacity(0.16),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.tealAccent, width: 1.4),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.notifications_active_rounded, color: Colors.tealAccent, size: 18),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '📅 ${programadasLiberadasD1.length} O.S. Programada(s) liberada(s) para despacho (D-1 / Hoje)!',
                                  style: const TextStyle(color: Colors.tealAccent, fontSize: 11.5, fontWeight: FontWeight.bold),
                                ),
                              ),
                              const Text('DESPACHAR', style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.bold)),
                            ],
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: tabs.map((item) {
                            final String id = item['id'] as String;
                            final String label = item['label'] as String;
                            final Color cor = item['cor'] as Color;
                            final int qtd = todos.where((o) => _pertenceAoFiltro(o, id)).length;
                            final bool sel = _filtroStatus == id;
                            return Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: InkWell(
                                onTap: () => setState(() => _filtroStatus = id),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 10),
                                  decoration: BoxDecoration(
                                    color: sel ? cor.withOpacity(0.22) : corCardFundo,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: sel ? cor : Colors.white12, width: sel ? 1.5 : 1),
                                  ),
                                  child: Text(
                                    '$label ($qtd)',
                                    style: TextStyle(
                                      color: sel ? cor : Colors.grey.shade400,
                                      fontWeight: sel ? FontWeight.bold : FontWeight.w500,
                                      fontSize: 10.5,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ),
                    Expanded(
                      child: filtrados.isEmpty
                          ? const Center(
                              child: Padding(
                                padding: EdgeInsets.all(24),
                                child: Text('Nenhuma O.S. encontrada para este filtro.', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey, fontSize: 13)),
                              ),
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                              itemCount: filtrados.length,
                              itemBuilder: (_, i) {
                                final os = filtrados[i];
                                final sec = CicloOSHelper.parsearDescricao(os.descricaoProblema);
                                final frentes = CicloOSHelper.parsearFrentesParalelas(os.descricaoProblema);
                                final bool aguardandoDecisao = os.status.toLowerCase().contains('escritório') ||
                                    os.status.toLowerCase().contains('escritorio') ||
                                    os.status.toLowerCase() == 'concluída' ||
                                    os.status.toLowerCase() == 'concluida';

                                return Card(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () => _modalDetalhesOSAdmin(os),
                                    child: Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                                decoration: BoxDecoration(
                                                  color: _corPrioridade(os.prioridade).withAlpha(40),
                                                  borderRadius: BorderRadius.circular(6),
                                                  border: Border.all(color: _corPrioridade(os.prioridade)),
                                                ),
                                                child: Text("${os.numeroOS} • ${os.prioridade.toUpperCase()}", style: TextStyle(color: _corPrioridade(os.prioridade), fontWeight: FontWeight.bold, fontSize: 10.5)),
                                              ),
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                                decoration: BoxDecoration(color: _corStatus(os.status).withAlpha(30), borderRadius: BorderRadius.circular(6)),
                                                child: Text(os.status, style: TextStyle(color: _corStatus(os.status), fontWeight: FontWeight.bold, fontSize: 11)),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          Text(os.cliente, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5, color: corTextoClaro)),
                                          Padding(
                                            padding: const EdgeInsets.only(bottom: 2),
                                            child: Text(
                                              "📄 CPF/CNPJ: ${_mapaDocClientesAdm[os.cliente.trim().toLowerCase()] ?? 'Não informado'}",
                                              style: const TextStyle(fontSize: 11, color: corTextoClaro, fontWeight: FontWeight.bold),
                                            ),
                                          ),
                                          if (aguardandoDecisao)
                                            Container(
                                              margin: const EdgeInsets.only(top: 4, bottom: 4),
                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                              decoration: BoxDecoration(
                                                color: Colors.orange.withOpacity(0.2),
                                                borderRadius: BorderRadius.circular(6),
                                                border: Border.all(color: Colors.orangeAccent, width: 1.2),
                                              ),
                                              child: const Row(
                                                children: [
                                                  Icon(Icons.notification_important_rounded, color: Colors.orangeAccent, size: 16),
                                                  SizedBox(width: 6),
                                                  Expanded(
                                                    child: Text(
                                                      '⚠️ AGUARDANDO DECISÃO DA TORRE DE CONTROLE',
                                                      style: TextStyle(color: Colors.orangeAccent, fontSize: 10.5, fontWeight: FontWeight.bold),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          if (os.endereco.isNotEmpty) Text("📍 ${os.endereco}", style: const TextStyle(fontSize: 11, color: corCianoSuave)),
                                          if (os.telefone.isNotEmpty) Text("📞 ${os.telefone}", style: const TextStyle(fontSize: 11, color: Colors.grey)),
                                          const SizedBox(height: 4),
                                          Row(
                                            children: [
                                              const Icon(Icons.person, size: 13, color: corCianoSuave),
                                              const SizedBox(width: 4),
                                              Text("Técnico: ${os.tecnicoDesignado}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: corTextoClaro)),
                                              const Spacer(),
                                              Text("Aberta: ${os.dataAbertura}", style: const TextStyle(fontSize: 10, color: Colors.grey)),
                                            ],
                                          ),
                                          if (os.equipamentos.isNotEmpty) ...[
                                            const SizedBox(height: 5),
                                            Wrap(
                                              spacing: 5,
                                              runSpacing: 4,
                                              children: os.equipamentos
                                                  .map((eq) => Container(
                                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                        decoration: BoxDecoration(
                                                          color: const Color(0xFF142030),
                                                          borderRadius: BorderRadius.circular(5),
                                                          border: Border.all(color: corCianoSuave.withOpacity(0.4)),
                                                        ),
                                                        child: Text("⚙️ ${eq.tipo} • ${eq.marca}", style: const TextStyle(fontSize: 10, color: corCianoSuave)),
                                                      ))
                                                  .toList(),
                                            ),
                                          ],
                                          const SizedBox(height: 6),
                                          Container(
                                            width: double.infinity,
                                            padding: const EdgeInsets.all(8),
                                            decoration: BoxDecoration(color: const Color(0x33000000), borderRadius: BorderRadius.circular(6)),
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(sec.solicitacaoInicial, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: corTextoClaro)),
                                                if (sec.itensPecas.isNotEmpty) ...[
                                                  const Divider(height: 10, color: Colors.white12),
                                                  const Text("Peças / Serviços:", style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                                                  Text(sec.itensPecas.map((e) => "• $e").join('\n'), maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: corTextoClaro)),
                                                ],
                                                if (sec.etapaCorpo.isNotEmpty) ...[
                                                  const Divider(height: 10, color: Colors.white12),
                                                  Text("📌 ${sec.etapaTitulo}", style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Colors.amberAccent)),
                                                  Text(sec.etapaCorpo, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.white70)),
                                                ],
                                              ],
                                            ),
                                          ),
                                          if (frentes.temFrentesParalelas) _construirBlocoFrentesParalelas(frentes),
                                          if (os.observacaoTecnico != null && os.observacaoTecnico!.trim().isNotEmpty) ...[
                                            const SizedBox(height: 5),
                                            Container(
                                              width: double.infinity,
                                              padding: const EdgeInsets.all(6),
                                              decoration: BoxDecoration(color: const Color(0x2625D366), borderRadius: BorderRadius.circular(6)),
                                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text("Laudos / Devolutivas:", style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: corVerdeWhats)), const SizedBox(height: 3), Text(_formatarLaudoNumerado(os.observacaoTecnico), style: const TextStyle(fontSize: 11, height: 1.38, color: corVerdeWhats))]),
                                            ),
                                          ],
                                          const Divider(height: 12),
                                          SingleChildScrollView(
                                            scrollDirection: Axis.horizontal,
                                            child: Row(
                                              mainAxisAlignment: MainAxisAlignment.end,
                                              children: [
                                                OutlinedButton.icon(
                                                  style: OutlinedButton.styleFrom(
                                                    side: const BorderSide(color: Colors.orangeAccent, width: 1),
                                                    foregroundColor: Colors.orangeAccent,
                                                    visualDensity: VisualDensity.compact,
                                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                  ),
                                                  icon: const Icon(Icons.alt_route_rounded, size: 13),
                                                  label: const Text('Despachar', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                                  onPressed: () => _modalDespacharCicloOS(os),
                                                ),
                                                const SizedBox(width: 5),
                                                OutlinedButton.icon(
                                                  style: OutlinedButton.styleFrom(
                                                    side: const BorderSide(color: corCianoEletrico, width: 1),
                                                    foregroundColor: corCianoEletrico,
                                                    visualDensity: VisualDensity.compact,
                                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                  ),
                                                  icon: const Icon(Icons.edit_note, size: 14),
                                                  label: const Text('Editar', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                                  onPressed: () => _modalEditarOSCompleta(os),
                                                ),
                                                const SizedBox(width: 5),
                                                OutlinedButton.icon(
                                                  style: OutlinedButton.styleFrom(
                                                    side: const BorderSide(color: corVerdeWhats, width: 1),
                                                    foregroundColor: corVerdeWhats,
                                                    visualDensity: VisualDensity.compact,
                                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                  ),
                                                  icon: const Icon(Icons.share, size: 13),
                                                  label: const Text('Whats', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                                  onPressed: () => _gerarDocOS(os, 'whats'),
                                                ),
                                                const SizedBox(width: 5),
                                                OutlinedButton.icon(
                                                  style: OutlinedButton.styleFrom(
                                                    side: const BorderSide(color: corCianoSuave, width: 1),
                                                    foregroundColor: corCianoSuave,
                                                    visualDensity: VisualDensity.compact,
                                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                  ),
                                                  icon: const Icon(Icons.print, size: 13),
                                                  label: const Text('Print', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                                  onPressed: () => _gerarDocOS(os, 'imprimir'),
                                                ),
                                                const SizedBox(width: 5),
                                                OutlinedButton.icon(
                                                  style: OutlinedButton.styleFrom(
                                                    side: const BorderSide(color: Colors.redAccent, width: 1),
                                                    foregroundColor: Colors.redAccent,
                                                    backgroundColor: Colors.redAccent.withOpacity(0.08),
                                                    visualDensity: VisualDensity.compact,
                                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                  ),
                                                  icon: const Icon(Icons.delete_outline, size: 13, color: Colors.redAccent),
                                                  label: const Text('Excluir', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.redAccent)),
                                                  onPressed: () => _confirmarExcluirOS(os.id),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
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
}