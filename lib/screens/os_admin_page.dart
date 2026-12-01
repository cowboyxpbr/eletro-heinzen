import '../modulo_documentos.dart';
// ============================================================================
// TORRE DE CONTROLE ÚNICA: GERIR CICLO DE O.S.
// lib/screens/os_admin_page.dart
// ============================================================================

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../app_base.dart';
import '../models/os_model.dart';

class TelaOSAdmin extends StatefulWidget {
  const TelaOSAdmin({super.key});

  @override
  State<TelaOSAdmin> createState() => _TelaOSAdminState();
}

class _TelaOSAdminState extends State<TelaOSAdmin> {
  void _abrirBuscaCliente(
    StateSetter setDialogState,
    TextEditingController clienteC,
    TextEditingController foneC,
    TextEditingController endC,
    TextEditingController docC,
    TextEditingController respC,
    TextEditingController emailC,
    TextEditingController bairroC,
    TextEditingController cidadeC,
    TextEditingController compC,
  ) {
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
              final n = (c.nome).toLowerCase();
              final t = (c.telefone).toLowerCase();
              final e = (c.endereco).toLowerCase();
              return n.contains(b) || t.contains(b) || e.contains(b);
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
                                final foneStr = cli.telefone;
                                final endStr = cli.endereco;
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
                                      "${foneStr.isNotEmpty ? '📞 $foneStr' : ''} ${endStr.isNotEmpty ? '• 📍 $endStr' : ''}".trim(),
                                      style: const TextStyle(fontSize: 11, color: Colors.grey),
                                    ),
                                    onTap: () {
                                      setDialogState(() {
                                        clienteC.text = cli.nome;
                                        foneC.text = foneStr;
                                        endC.text = endStr;
                                        docC.text = cli.documento;
                                        respC.text = cli.responsavel;
                                        emailC.text = cli.email;
                                        bairroC.text = cli.bairro;
                                        cidadeC.text = cli.cidade;
                                        compC.text = cli.complemento;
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

    final listaTec = _tecnicosDeCampo.isNotEmpty ? _tecnicosDeCampo : _tecnicos;
    String destinoStart = 'Rua';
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
                                    ScaffoldMessenger.of(ctx).showSnackBar(
                                      const SnackBar(backgroundColor: Colors.green, content: Text('✅ Cliente completo salvo no cadastro!')),
                                    );
                                  }
                                } catch (e) {
                                  if (ctx.mounted) {
                                    ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro ao salvar cliente: $e')));
                                  }
                                } finally {
                                  if (ctx.mounted) setD(() => salvandoCliente = false);
                                }
                              },
                      ),
                    ],
                  ),
                  const Divider(height: 14),
                  const Text('DESTINO INICIAL (START DA O.S.):', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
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
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: probC,
                    minLines: 2,
                    maxLines: 4,
                    decoration: const InputDecoration(labelText: 'Descrição do Problema / Serviço *', alignLabelWithHint: true),
                  ),
                  const SizedBox(height: 10),
                  if (listaTec.isNotEmpty)
                    DropdownButtonFormField<String>(
                      value: listaTec.any((t) => t.usuario.trim().toLowerCase() == tecSel) ? tecSel : listaTec.first.usuario.trim().toLowerCase(),
                      dropdownColor: const Color(0xFF142030),
                      decoration: const InputDecoration(labelText: 'Técnico Designado', isDense: true),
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
                        ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(backgroundColor: Colors.amber, content: Text('Preencha cliente e problema!')));
                        return;
                      }
                      setD(() => salvando = true);
                      try {
                        final numOS = "OS-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}";
                        final bool ehBancada = destinoStart == 'Bancada';
                        final descEstruturada = CicloOSHelper.montarDescricaoDespacho(
                          descricaoAtual: p,
                          etapaTitulo: ehBancada ? 'BANCADA / OFICINA' : 'RUA / CAMPO',
                          instrucoes: 'Atendimento inicial',
                        );
                        final dados = {
                          'numero_os': numOS,
                          'cliente': c,
                          'telefone': foneC.text.trim(),
                          'endereco': endC.text.trim(),
                          'descricao_problema': descEstruturada,
                          'tecnico_designado': tecSel.trim().toLowerCase(),
                          'prioridade': ehBancada ? 'Oficina' : prioridade,
                          'status': ehBancada ? CicloOSStatus.emBancada : CicloOSStatus.pendenteRua,
                          'data_abertura': DateFormat('dd/MM/yyyy • HH:mm').format(DateTime.now()),
                          'visualizado_pelo_tecnico': false,
                        };
                        await supabase.from('ordens_servico').insert(dados);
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

  final Map<String, String> _mapaDocClientesAdm = {};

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

  List<DadosCliente> _listaClientesCache = [];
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

  late final Stream<List<Map<String, dynamic>>> _stream;
  List<UsuarioApp> _tecnicos = [];
  String _filtroStatus = 'A Decidir';
  String _filtroPesquisa = '';
  bool _mostrarBusca = false;

  List<UsuarioApp> get _tecnicosDeCampo =>
      _tecnicos.where((u) => !u.isMaster && u.usuario.trim().toLowerCase() != 'admin').toList();

  @override
  void initState() {
    super.initState();
    _stream = Supabase.instance.client
        .from('ordens_servico')
        .stream(primaryKey: ['id'])
        .order('id', ascending: false);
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
    if (st.contains('escritório') || st.contains('escritorio')) return Colors.orangeAccent;
    if (st.contains('bancada') || st.contains('oficina')) return Colors.deepOrangeAccent;
    if (st.contains('orçamento') || st.contains('orcamento')) return Colors.amberAccent;
    if (st.contains('faturamento')) return Colors.lightBlueAccent;
    if (st == 'faturada' || st == 'concluída' || st == 'concluida') return corVerdeWhats;
    if (st == 'em andamento') return Colors.amberAccent;
    return corCianoSuave;
  }

  void _modalAlterarClienteOS(OrdemServico os) {
    final novoNomeCtrl = TextEditingController(text: os.cliente);
    final novoFoneCtrl = TextEditingController(text: os.telefone);
    final novoEndCtrl = TextEditingController(text: os.endereco);
    bool salvando = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corCianoEletrico)),
          title: Row(
            children: [
              const Icon(Icons.person_pin_rounded, color: corCianoEletrico, size: 22),
              const SizedBox(width: 8),
              Expanded(child: Text("Alterar Cliente (${os.numeroOS})", style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white))),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text("Substitua o nome genérico pelo cliente real:", style: TextStyle(color: Colors.grey, fontSize: 11.5)),
                const SizedBox(height: 12),
                TextField(controller: novoNomeCtrl, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Nome do Cliente / Condomínio *', isDense: true)),
                const SizedBox(height: 8),
                TextField(controller: novoFoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Telefone / WhatsApp', isDense: true)),
                const SizedBox(height: 8),
                TextField(controller: novoEndCtrl, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Endereço da Obra', isDense: true)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black),
              onPressed: salvando
                  ? null
                  : () async {
                      final n = novoNomeCtrl.text.trim();
                      if (n.isEmpty) return;
                      setD(() => salvando = true);
                      try {
                        final idNum = int.tryParse(os.id.toString()) ?? os.id;
                        await Supabase.instance.client.from('ordens_servico').update({
                          'cliente': n,
                          'telefone': novoFoneCtrl.text.trim(),
                          'endereco': novoEndCtrl.text.trim(),
                        }).eq('id', idNum!);

                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(backgroundColor: Colors.green, content: Text('✅ Cliente de ${os.numeroOS} atualizado para "$n"!')),
                          );
                        }
                      } catch (e) {
                        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro: $e')));
                      } finally {
                        if (ctx.mounted) setD(() => salvando = false);
                      }
                    },
              child: const Text('Salvar Cliente', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  void _modalDetalhesOSAdmin(OrdemServico os) {
    final sec = CicloOSHelper.parsearDescricao(os.descricaoProblema);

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
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: _corPrioridade(os.prioridade).withAlpha(40), borderRadius: BorderRadius.circular(6), border: Border.all(color: _corPrioridade(os.prioridade))),
                      child: Text("${os.numeroOS} • ${os.prioridade.toUpperCase()}", style: TextStyle(color: _corPrioridade(os.prioridade), fontWeight: FontWeight.bold, fontSize: 11)),
                    ),
                    Text(os.status.toUpperCase(), style: TextStyle(color: _corStatus(os.status), fontWeight: FontWeight.bold, fontSize: 11)),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: Text(os.cliente, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: corTextoClaro))),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(side: const BorderSide(color: corCianoEletrico), visualDensity: VisualDensity.compact),
                      icon: const Icon(Icons.edit, size: 13, color: corCianoEletrico),
                      label: const Text('Alterar Cliente', style: TextStyle(color: corCianoEletrico, fontSize: 11)),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _modalAlterarClienteOS(os);
                      },
                    ),
                  ],
                ),
                Text("📄 CPF/CNPJ: ${_mapaDocClientesAdm[os.cliente.trim().toLowerCase()] ?? 'Não informado'}", style: const TextStyle(fontSize: 11, color: Colors.grey)),
                if (os.telefone.isNotEmpty) Text("📞 Telefone: ${os.telefone}", style: const TextStyle(fontSize: 11.5, color: corCianoSuave)),
                if (os.endereco.isNotEmpty) Text("📍 Endereço: ${os.endereco}", style: const TextStyle(fontSize: 11.5, color: corTextoClaro)),
                const SizedBox(height: 10),
                Text("👤 Técnico Designado: ${os.tecnicoDesignado}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: corCianoEletrico)),
                Text("📅 Aberta em: ${os.dataAbertura}", style: const TextStyle(fontSize: 11, color: Colors.grey)),
                if (os.equipamentos.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text("Equipamentos:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: corCianoEletrico)),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: os.equipamentos
                        .map((e) => Chip(
                              visualDensity: VisualDensity.compact,
                              backgroundColor: const Color(0xFF142030),
                              label: Text("${e.tipo} • ${e.marca} ${e.modelo}".trim(), style: const TextStyle(fontSize: 10.5, color: corTextoClaro)),
                            ))
                        .toList(),
                  ),
                ],
                const SizedBox(height: 10),
                const Text("Solicitação Inicial:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: corTextoClaro)),
                const SizedBox(height: 4),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: const Color(0x33000000), borderRadius: BorderRadius.circular(8)),
                  child: Text(sec.solicitacaoInicial, style: const TextStyle(fontSize: 12.5, color: corTextoClaro)),
                ),
                if (sec.etapaCorpo.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text("Etapa Atual (${sec.etapaTitulo}):", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.amberAccent)),
                  const SizedBox(height: 4),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: Colors.amberAccent.withOpacity(0.1), borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.amberAccent.withOpacity(0.35))),
                    child: Text(sec.etapaCorpo, style: const TextStyle(fontSize: 12, color: corTextoClaro)),
                  ),
                ],
                if (os.observacaoTecnico != null && os.observacaoTecnico!.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text("Último Laudo / Devolutiva:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: corVerdeWhats)),
                  const SizedBox(height: 4),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: const Color(0x2625D366), borderRadius: BorderRadius.circular(8), border: Border.all(color: corVerdeWhats.withOpacity(0.5))),
                    child: Text(os.observacaoTecnico!, style: const TextStyle(fontSize: 12, color: corVerdeWhats)),
                  ),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(backgroundColor: Colors.orangeAccent, foregroundColor: Colors.black),
                        icon: const Icon(Icons.alt_route_rounded, size: 16),
                        label: const Text('Despachar Destino'),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _modalDespacharCicloOS(os);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.grey)),
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Fechar', style: TextStyle(color: Colors.white70)),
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

    final List<String> itensOrcSemPreco = _extrairItensOrcamentoSemPreco(orcVinculado);
    final Set<int> itensSelecionados = Set<int>.from(List.generate(itensOrcSemPreco.length, (i) => i));
    final double valorOrc = (orcVinculado?['valor_total'] is num) ? (orcVinculado!['valor_total'] as num).toDouble() : 0.0;
    final String descOrcIntegral = (orcVinculado?['descricao_itens'] ?? '').toString().trim();

    final listaTec = _tecnicosDeCampo.isNotEmpty ? _tecnicosDeCampo : _tecnicos;
    final motivoC = TextEditingController();
    String destinoEscolhido = os.status.toLowerCase() == 'faturada' ? 'Garantia' : 'Bancada';
    String subDestinoGarantia = 'Bancada';
    String prioridadeRua = (os.prioridade == 'Oficina' || os.prioridade == 'GARANTIA') ? 'Normal' : os.prioridade;
    if (!['Normal', 'Urgente', 'Emergência', 'Plantão'].contains(prioridadeRua)) {
      prioridadeRua = 'Normal';
    }

    String tecnicoSel = os.tecnicoDesignado.trim().toLowerCase();
    if (listaTec.isNotEmpty && !listaTec.any((t) => t.usuario.trim().toLowerCase() == tecnicoSel || t.nome.trim().toLowerCase() == tecnicoSel)) {
      tecnicoSel = listaTec.first.usuario.trim().toLowerCase();
    } else if (listaTec.isNotEmpty) {
      final match = listaTec.firstWhere(
        (t) => t.usuario.trim().toLowerCase() == tecnicoSel || t.nome.trim().toLowerCase() == tecnicoSel,
        orElse: () => listaTec.first,
      );
      tecnicoSel = match.usuario.trim().toLowerCase();
    }

    bool enviando = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final bool precisaTecnico = destinoEscolhido == 'Bancada' || destinoEscolhido == 'Rua' || destinoEscolhido == 'Garantia';
          final bool ehEtapaRua = destinoEscolhido == 'Rua' || (destinoEscolhido == 'Garantia' && subDestinoGarantia == 'Rua');
          final bool ehEtapaBancada = destinoEscolhido == 'Bancada' || (destinoEscolhido == 'Garantia' && subDestinoGarantia == 'Bancada');

          return AlertDialog(
            backgroundColor: corCardFundo,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: Colors.amberAccent, width: 1.5),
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
                          label: const Text('🛠️ Bancada / Oficina', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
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

                    if (precisaTecnico && itensOrcSemPreco.isNotEmpty) ...[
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
                                if (itensSelecionados.length == itensOrcSemPreco.length) {
                                  itensSelecionados.clear();
                                } else {
                                  itensSelecionados.addAll(List.generate(itensOrcSemPreco.length, (i) => i));
                                }
                              });
                            },
                            child: Text(
                              itensSelecionados.length == itensOrcSemPreco.length ? 'Desmarcar' : 'Todos',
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
                          itemCount: itensOrcSemPreco.length,
                          itemBuilder: (_, idx) {
                            final checked = itensSelecionados.contains(idx);
                            return CheckboxListTile(
                              dense: true,
                              activeColor: corCianoEletrico,
                              checkColor: Colors.black,
                              value: checked,
                              title: Text(itensOrcSemPreco[idx], style: const TextStyle(fontSize: 11.5, color: corTextoClaro)),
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

                    if (precisaTecnico && listaTec.isNotEmpty) ...[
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
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.amberAccent, foregroundColor: Colors.black),
                icon: enviando
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2))
                    : const Icon(Icons.check_circle_rounded, size: 16),
                label: const Text('Confirmar Despacho', style: TextStyle(fontWeight: FontWeight.bold)),
                onPressed: enviando
                    ? null
                    : () async {
                        final motivo = motivoC.text.trim();
                        if (motivo.isEmpty) {
                          ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Preencha as instruções!')));
                          return;
                        }
                        setD(() => enviando = true);
                        try {
                          String novoStatus = CicloOSStatus.pendenteRua;
                          String novaPrioridade = os.prioridade;
                          String descAtualizada = os.descricaoProblema;
                          String obsTexto = os.observacaoTecnico ?? '';

                          final List<String> itensMarcados = [];
                          for (final idx in itensSelecionados) {
                            if (idx >= 0 && idx < itensOrcSemPreco.length) {
                              itensMarcados.add(itensOrcSemPreco[idx]);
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
                            final sec = CicloOSHelper.parsearDescricao(os.descricaoProblema);
                            final descBase = descOrcIntegral.isNotEmpty
                                ? "[${os.numeroOS}] $descOrcIntegral\n[Obs. Torre: $motivo]"
                                : "[${os.numeroOS}] ${sec.solicitacaoInicial}\n${os.observacaoTecnico ?? ''}\n[Obs. Torre: $motivo]".trim();

                            // Atualiza ou insere sem duplicar em servicos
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
                            tecnicoDesignado: precisaTecnico ? tecnicoSel : os.tecnicoDesignado,
                            descricaoProblema: descAtualizada,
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

    switch (filtro) {
      case 'A Decidir':
        return st.contains('escritório') || st.contains('escritorio') || st == 'concluída' || st == 'concluida';
      case 'Bancada':
        return st == 'em reparo de bancada' || st.contains('bancada') || st.contains('oficina');
      case 'Rua':
        return (st == 'pendente' || st == 'em andamento') && !st.contains('bancada') && !st.contains('oficina');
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

                final tabs = [
                  {'id': 'A Decidir', 'label': '🎯 A Decidir', 'cor': Colors.orangeAccent},
                  {'id': 'Bancada', 'label': '🛠️ Bancada', 'cor': Colors.deepOrangeAccent},
                  {'id': 'Rua', 'label': '🚗 Rua', 'cor': corCianoEletrico},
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
                                          Row(
                                            children: [
                                              Expanded(child: Text(os.cliente, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5, color: corTextoClaro))),
                                              IconButton(
                                                icon: const Icon(Icons.edit_note, color: corCianoEletrico, size: 20),
                                                tooltip: 'Alterar Cliente',
                                                onPressed: () => _modalAlterarClienteOS(os),
                                              ),
                                            ],
                                          ),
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
                                          const SizedBox(height: 6),
                                          Container(
                                            width: double.infinity,
                                            padding: const EdgeInsets.all(8),
                                            decoration: BoxDecoration(color: const Color(0x33000000), borderRadius: BorderRadius.circular(6)),
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(sec.solicitacaoInicial, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: corTextoClaro)),
                                                if (sec.etapaCorpo.isNotEmpty) ...[
                                                  const Divider(height: 10, color: Colors.white12),
                                                  Text("📌 ${sec.etapaTitulo}", style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Colors.amberAccent)),
                                                  Text(sec.etapaCorpo, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.white70)),
                                                ],
                                              ],
                                            ),
                                          ),
                                          if (os.observacaoTecnico != null && os.observacaoTecnico!.trim().isNotEmpty) ...[
                                            const SizedBox(height: 5),
                                            Container(
                                              width: double.infinity,
                                              padding: const EdgeInsets.all(6),
                                              decoration: BoxDecoration(color: const Color(0x2625D366), borderRadius: BorderRadius.circular(6)),
                                              child: Text("Laudo: ${os.observacaoTecnico}", maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: corVerdeWhats)),
                                            ),
                                          ],
                                          const Divider(height: 12),
                                          Wrap(
                                            alignment: WrapAlignment.end,
                                            spacing: 5,
                                            runSpacing: 4,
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
                                                label: const Text('Despachar Destino', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                                                onPressed: () => _modalDespacharCicloOS(os),
                                              ),
                                              OutlinedButton.icon(
                                                style: OutlinedButton.styleFrom(
                                                  side: const BorderSide(color: corVerdeWhats, width: 1),
                                                  foregroundColor: corVerdeWhats,
                                                  visualDensity: VisualDensity.compact,
                                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                ),
                                                icon: const Icon(Icons.share, size: 13),
                                                label: const Text('Whats', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                                                onPressed: () => _gerarDocOS(os, 'whats'),
                                              ),
                                              OutlinedButton.icon(
                                                style: OutlinedButton.styleFrom(
                                                  side: const BorderSide(color: corCianoEletrico, width: 1),
                                                  foregroundColor: corCianoEletrico,
                                                  visualDensity: VisualDensity.compact,
                                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                ),
                                                icon: const Icon(Icons.print, size: 13),
                                                label: const Text('Imprimir', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                                                onPressed: () => _gerarDocOS(os, 'imprimir'),
                                              ),
                                              IconButton(
                                                visualDensity: VisualDensity.compact,
                                                icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 18),
                                                tooltip: 'Excluir O.S.',
                                                onPressed: () => _confirmarExcluirOS(os.id),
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