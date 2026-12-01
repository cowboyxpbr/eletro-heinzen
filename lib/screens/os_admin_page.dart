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
  final Map<String, String> _mapaDocClientesAdm = {};
  List<DadosCliente> _listaClientesCache = [];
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
      locais.sort((a, b) => a.nome.trim().toLowerCase().compareTo(b.nome.trim().toLowerCase()));
      if (mounted) setState(() => _listaClientesCache = locais);
      final res = await supabase.from('clientes').select().timeout(const Duration(seconds: 10));
      if (res.isNotEmpty) {
        final remotos = (res as List).map((m) => DadosCliente.fromMap(Map<String, dynamic>.from(m))).toList();
        remotos.sort((a, b) => a.nome.trim().toLowerCase().compareTo(b.nome.trim().toLowerCase()));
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
    void Function(DadosCliente cli)? onClienteEscolhido,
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
                  c.endereco.toLowerCase().contains(b) ||
                  c.zelador.toLowerCase().contains(b);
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
                          '🔍 Selecionar Cliente (A → Z)',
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
                        hintText: 'Buscar por nome, telefone, síndico ou zelador...',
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
                              child: Text('Nenhum cliente encontrado.', style: TextStyle(color: Colors.grey, fontSize: 12)),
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
                                      "${cli.responsavel.isNotEmpty ? '👔 ' + cli.responsavel + ' ' : ''}${cli.zelador.isNotEmpty ? '• 🔑 ' + cli.zelador : ''}".trim(),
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
                                        compC?.text = cli.complementoLimpo;
                                        if (onClienteEscolhido != null) {
                                          onClienteEscolhido(cli);
                                        }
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

    DadosCliente? clienteSelecionadoObj;
    String contatoLiberado = 'Sindico'; // Sindico | Zelador

    final listaTec = _tecnicosDeCampo.isNotEmpty ? _tecnicosDeCampo : _tecnicos;
    String destinoStart = 'Rua';
    String prioridade = 'Normal';

    // Cowboy pré-selecionado por padrão!
    String tecSel = 'cowboy';
    final cowboyExiste = listaTec.any((t) => t.usuario.trim().toLowerCase() == 'cowboy' || t.nome.trim().toLowerCase() == 'cowboy');
    if (!cowboyExiste && listaTec.isNotEmpty) {
      tecSel = listaTec.first.usuario.trim().toLowerCase();
    }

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
                        tooltip: 'Buscar Cliente Cadastrado (A → Z)',
                        onPressed: () => _abrirBuscaCliente(
                          setD,
                          clienteC,
                          foneC,
                          endC,
                          docC,
                          respC,
                          emailC,
                          bairroC,
                          cidadeC,
                          compC,
                          (cli) {
                            clienteSelecionadoObj = cli;
                            contatoLiberado = 'Sindico';
                            foneC.text = cli.telefone;
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (clienteSelecionadoObj != null &&
                      (clienteSelecionadoObj!.zelador.isNotEmpty || clienteSelecionadoObj!.zeladorWhatsapp.isNotEmpty)) ...[
                    const Text('Liberar contato para o técnico de campo:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.amberAccent)),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      children: [
                        ChoiceChip(
                          label: Text("👔 Síndico: ${clienteSelecionadoObj!.responsavel.isNotEmpty ? clienteSelecionadoObj!.responsavel : 'Padrão'}", style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                          selected: contatoLiberado == 'Sindico',
                          selectedColor: corCianoEletrico,
                          onSelected: (_) => setD(() {
                            contatoLiberado = 'Sindico';
                            foneC.text = clienteSelecionadoObj!.telefone;
                          }),
                        ),
                        ChoiceChip(
                          label: Text("🔑 Zelador: ${clienteSelecionadoObj!.zelador.isNotEmpty ? clienteSelecionadoObj!.zelador : 'Zelador'}", style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                          selected: contatoLiberado == 'Zelador',
                          selectedColor: Colors.amberAccent,
                          onSelected: (_) => setD(() {
                            contatoLiberado = 'Zelador';
                            foneC.text = clienteSelecionadoObj!.zeladorWhatsapp.isNotEmpty
                                ? clienteSelecionadoObj!.zeladorWhatsapp
                                : clienteSelecionadoObj!.telefone;
                          }),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: foneC,
                          keyboardType: TextInputType.phone,
                          decoration: InputDecoration(
                            labelText: contatoLiberado == 'Zelador' ? 'WhatsApp (Zelador)' : 'WhatsApp (Síndico/Cliente)',
                            isDense: true,
                          ),
                        ),
                      ),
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
                                  locais.add(novo);
                                  locais.sort((a, b) => a.nome.trim().toLowerCase().compareTo(b.nome.trim().toLowerCase()));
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
                                      'complemento': novo.complementoComExtras,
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
                      decoration: const InputDecoration(labelText: 'Funcionário Designado (Padrão: cowboy)', isDense: true),
                      items: listaTec
                          .map((t) => DropdownMenuItem(
                                value: t.usuario.trim().toLowerCase(),
                                child: Text("${t.nome} (@${t.usuario})", style: const TextStyle(fontSize: 12)),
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
                        final descEstruturada = CicloOSHelper.montarDescricaoEstruturada(
                          solicitacaoInicial: p,
                          itensPecas: itensPecas,
                          etapaTitulo: ehBancada ? 'BANCADA / OFICINA' : 'RUA / CAMPO',
                          etapaCorpo: 'Instruções: Atendimento inicial',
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
                        final ins = await supabase.from('ordens_servico').insert(dados).select('id');
                        if (equips.isNotEmpty && ins.isNotEmpty && ins.first['id'] != null) {
                          try {
                            await supabase.from('ordens_servico').update({
                              'equipamentos': equips.map((e) => e.toMap()).toList(),
                            }).eq('id', ins.first['id']);
                          } catch (_) {}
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
                            SnackBar(backgroundColor: Colors.green, content: Text('✅ O.S. #$numOS iniciada com sucesso (Técnico: $tecSel)!')),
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
                    "🛠️ Bancada (${frentes.tecBancada}): ${frentes.bancadaConcluida ? 'CONCLUÍDA' : 'ATIVA'}",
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
                    "🚗 Rua (${frentes.tecRua}): ${frentes.ruaConcluida ? 'CONCLUÍDA' : (frentes.ruaAndamento ? 'EM CAMPO' : 'PENDENTE')}",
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

  /// Modo Leitura em TELA CHEIA no mesmo layout estruturado da edição
  void _modalDetalhesOSAdmin(OrdemServico os) {
    final sec = CicloOSHelper.parsearDescricao(os.descricaoProblema);
    final frentes = CicloOSHelper.parsearFrentesParalelas(os.descricaoProblema);

    showDialog(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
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
                Text("O.S. #${os.numeroOS}", style: const TextStyle(color: corCianoEletrico, fontSize: 16, fontWeight: FontWeight.bold)),
                Text("Status: ${os.status} • Prioridade: ${os.prioridade}", style: TextStyle(color: _corStatus(os.status), fontSize: 11, fontWeight: FontWeight.bold)),
              ],
            ),
            actions: [
              TextButton.icon(
                icon: const Icon(Icons.alt_route_rounded, color: Colors.orangeAccent, size: 18),
                label: const Text('Despachar', style: TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold)),
                onPressed: () {
                  Navigator.pop(ctx);
                  _modalDespacharCicloOS(os);
                },
              ),
              IconButton(
                tooltip: 'Editar O.S.',
                icon: const Icon(Icons.edit_note, color: corCianoEletrico, size: 22),
                onPressed: () {
                  Navigator.pop(ctx);
                  _modalEditarOSCompleta(os);
                },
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
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: corCardFundo,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: corCianoEletrico.withOpacity(0.4)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(os.cliente, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16.5, color: corTextoClaro)),
                        const SizedBox(height: 3),
                        Text("📄 CPF/CNPJ: ${_mapaDocClientesAdm[os.cliente.trim().toLowerCase()] ?? 'Não informado'}", style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
                        if (os.telefone.isNotEmpty) Text("📞 Telefone / WhatsApp: ${os.telefone}", style: const TextStyle(fontSize: 11.5, color: corCianoSuave)),
                        if (os.endereco.isNotEmpty) Text("📍 Endereço da Obra: ${os.endereco}", style: const TextStyle(fontSize: 11.5, color: corTextoClaro)),
                        const Divider(color: Colors.white24, height: 16),
                        Row(
                          children: [
                            const Icon(Icons.person, size: 14, color: corCianoSuave),
                            const SizedBox(width: 4),
                            Text("Técnico: ${os.tecnicoDesignado}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: corTextoClaro)),
                            const Spacer(),
                            Text("Abertura: ${os.dataAbertura}", style: const TextStyle(fontSize: 10.5, color: Colors.grey)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (os.equipamentos.isNotEmpty) ...[
                    const Text('Equipamentos Avaliados:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corCianoEletrico)),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: os.equipamentos
                          .map((e) => Chip(
                                visualDensity: VisualDensity.compact,
                                backgroundColor: const Color(0xFF142030),
                                side: BorderSide(color: corCianoSuave.withOpacity(0.5)),
                                label: Text("${e.tipo} • ${e.marca} ${e.modelo} (${e.potencia} / ${e.tensao})".trim(), style: const TextStyle(fontSize: 11, color: corTextoClaro)),
                              ))
                          .toList(),
                    ),
                    const SizedBox(height: 12),
                  ],
                  const Text('Solicitação / Parecer Técnico:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corCianoEletrico)),
                  const SizedBox(height: 4),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: corCardFundo, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white12)),
                    child: Text(sec.solicitacaoInicial, style: const TextStyle(fontSize: 13, color: corTextoClaro)),
                  ),
                  const SizedBox(height: 12),
                  if (sec.itensPecas.isNotEmpty) ...[
                    const Text('Peças & Serviços Discriminados:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corCianoEletrico)),
                    const SizedBox(height: 4),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: const Color(0xFF142030), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white12)),
                      child: Text(sec.itensPecas.map((e) => "• $e").join('\n'), style: const TextStyle(fontSize: 12.5, color: corTextoClaro)),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (frentes.temFrentesParalelas) ...[
                    _construirBlocoFrentesParalelas(frentes),
                    const SizedBox(height: 12),
                  ],
                  if (sec.etapaCorpo.isNotEmpty) ...[
                    Text("Etapa Atual (${sec.etapaTitulo}):", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.amberAccent)),
                    const SizedBox(height: 4),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: Colors.amberAccent.withOpacity(0.1), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.amberAccent.withOpacity(0.4))),
                      child: Text(sec.etapaCorpo, style: const TextStyle(fontSize: 12.5, color: corTextoClaro)),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (os.observacaoTecnico != null && os.observacaoTecnico!.trim().isNotEmpty) ...[
                    const Text('Último Laudo / Devolutiva Técnica:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corVerdeWhats)),
                    const SizedBox(height: 4),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(color: const Color(0x2625D366), borderRadius: BorderRadius.circular(10), border: Border.all(color: corVerdeWhats.withOpacity(0.5))),
                      child: Text(os.observacaoTecnico!, style: const TextStyle(fontSize: 12.5, color: corVerdeWhats)),
                    ),
                    const SizedBox(height: 16),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(backgroundColor: Colors.orangeAccent, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 12)),
                          icon: const Icon(Icons.alt_route_rounded, size: 18),
                          label: const Text('Despachar Destino', style: TextStyle(fontWeight: FontWeight.bold)),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _modalDespacharCicloOS(os);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(side: const BorderSide(color: corCianoEletrico), foregroundColor: corCianoEletrico, padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14)),
                        icon: const Icon(Icons.edit_note, size: 18),
                        label: const Text('Editar O.S.'),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _modalEditarOSCompleta(os);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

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
}
