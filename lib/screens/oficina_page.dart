import '../servico_licenca_bugs.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../app_base.dart';
import '../models/os_model.dart';
import '../widgets/equipamentos_os_widget.dart';

// ============================================================================
// OFICINA PRIME: BANCADA, SUPORTE A FRENTE PARALELA E RETORNO AO CICLO DE O.S.
// lib/screens/oficina_page.dart
// ============================================================================

class TelaOficina extends StatefulWidget {
  final UsuarioApp usuarioLogado;
  const TelaOficina({super.key, required this.usuarioLogado});

  @override
  State<TelaOficina> createState() => _TelaOficinaState();
}

class _TelaOficinaState extends State<TelaOficina> {
  late final Stream<List<Map<String, dynamic>>> _stream;
  List<UsuarioApp> _tecnicos = [];
  String _filtroStatus = 'Bancada';
  String _filtroTecnico = 'Todos';
  String _filtroTexto = '';
  bool _modoGeral = false;
  List<OrdemServico> _listaOffline = [];

  Future<void> _carregarCacheLocal() async {
    try {
      final locais = await ServicoOS.carregarLocal();
      if (mounted && locais.isNotEmpty) {
        setState(() {
          _listaOffline = locais;
        });
      }
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    _stream = ServicoLicencaBugs.streamTabelaSegura('ordens_servico', orderBy: 'id', ascending: false);

    _carregarCacheLocal();
    final ehGestor = widget.usuarioLogado.isMaster || widget.usuarioLogado.isSenior;
    if (ehGestor) {
      _modoGeral = true;
      _carregarTecnicos();
    }
  }

  Future<void> _carregarTecnicos() async {
    try {
      final res = await Supabase.instance.client.from('usuarios').select().order('nome');
      if (mounted) {
        setState(() {
          _tecnicos = (res as List).map((m) => UsuarioApp.fromMap(m)).toList();
        });
      }
    } catch (_) {
      final locais = await CacheOffline.carregarUsuariosLocais();
      if (mounted) setState(() => _tecnicos = locais);
    }
  }

  void _modalEditarLaudoPecas(OrdemServico os) {
    final bool ehGestor = widget.usuarioLogado.isMaster || widget.usuarioLogado.isSenior;
    final textoInicial = ehGestor
        ? (os.observacaoTecnico ?? '')
        : CicloOSHelper.ocultarValoresParaTecnico(os.observacaoTecnico ?? '');
    final laudoCtrl = TextEditingController(text: textoInicial);
    bool salvando = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corCianoEletrico)),
          title: Row(
            children: [
              const Icon(Icons.edit_note_rounded, color: corCianoEletrico, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Laudo da Bancada & Peças (${os.numeroOS})', style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: Colors.white)),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("Cliente: ${os.cliente}", style: const TextStyle(color: corCianoSuave, fontSize: 13, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                const Text("Descreva o diagnóstico na bancada e liste as peças/serviços necessários:", style: TextStyle(color: Colors.grey, fontSize: 11)),
                const SizedBox(height: 8),
                TextField(
                  controller: laudoCtrl,
                  minLines: 4,
                  maxLines: 8,
                  decoration: const InputDecoration(
                    labelText: 'Itens / Peças / Diagnóstico da Bancada *',
                    hintText: 'Ex: Troca de rolamento 6204, rebobinamento, capacitor 35uF...',
                    alignLabelWithHint: true,
                  ),
                ),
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
                      final txt = laudoCtrl.text.trim();
                      if (txt.isEmpty) return;
                      setD(() => salvando = true);
                      try {
                        await ServicoOS.atualizarCicloOS(
                          id: os.id,
                          numeroOS: os.numeroOS,
                          novoStatus: os.status,
                          observacaoTecnico: txt,
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(backgroundColor: Colors.green, content: Text('✅ Laudo e peças da bancada salvos!')),
                          );
                        }
                      } catch (e) {
                        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro: $e')));
                      } finally {
                        if (ctx.mounted) setD(() => salvando = false);
                      }
                    },
              child: salvando
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2))
                  : const Text('Salvar Itens / Laudo', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  void _modalEnviarParaGerirCiclo(OrdemServico os) {
    final bool ehGestor = widget.usuarioLogado.isMaster || widget.usuarioLogado.isSenior;
    final frentes = CicloOSHelper.parsearFrentesParalelas(os.descricaoProblema);
    final bool ehParaleloAtivo = frentes.temFrenteBancada && frentes.bancadaAtiva;

    final obsCtrl = TextEditingController(
      text: ehParaleloAtivo
          ? ''
          : (ehGestor ? (os.observacaoTecnico ?? '') : CicloOSHelper.ocultarValoresParaTecnico(os.observacaoTecnico ?? '')),
    );
    bool enviando = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Colors.orangeAccent)),
          title: const Row(
            children: [
              Icon(Icons.alt_route_rounded, color: Colors.orangeAccent, size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text('Enviar para Gerir Ciclo de O.S.', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: Colors.white)),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("O.S. #${os.numeroOS} • ${os.cliente}", style: const TextStyle(color: corCianoSuave, fontSize: 13, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Text(
                  ehParaleloAtivo && frentes.ruaAtiva
                      ? "⚡ Execução simultânea: ao enviar sua parte, o status irá para Executado Parcial enquanto a Rua finaliza."
                      : "A O.S. retornará para Gerir Ciclo de O.S. (Torre de Controle) para o gestor decidir o próximo destino.",
                  style: const TextStyle(color: Colors.grey, fontSize: 11),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: obsCtrl,
                  minLines: 3,
                  maxLines: 6,
                  decoration: const InputDecoration(
                    labelText: 'Laudo / Peças Apuradas na Bancada *',
                    hintText: 'Descreva o que foi feito ou as peças necessárias...',
                    alignLabelWithHint: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.orangeAccent, foregroundColor: Colors.black),
              icon: enviando
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2))
                  : const Icon(Icons.send_rounded, size: 16),
              label: const Text('Enviar para Gerir Ciclo de O.S.', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
              onPressed: enviando
                  ? null
                  : () async {
                                            final temItensEquip = os.equipamentos.any((e) => e.itens.isNotEmpty);
                      final resumoEq = os.equipamentos.isNotEmpty ? resumirEquipamentosEItensTexto(os.equipamentos) : '';
                      final txtDigitado = obsCtrl.text.trim();
                      final txt = txtDigitado.isNotEmpty
                          ? txtDigitado
                          : (temItensEquip ? resumoEq : '');
                      if (txt.isEmpty) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Preencha o laudo ou lance itens nos equipamentos da bancada!')),
                        );
                        return;
                      }
                      setD(() => enviando = true);
                      try {
                        bool ambasConcluidas = true;
                        // Atualiza estado visual no celular na hora (independente de sinal)
                        setState(() {
                          os.observacaoTecnico = "[BANCADA - ${widget.usuarioLogado.nome}]: $txt";
                          if (ehParaleloAtivo) {
                            os.descricaoProblema = os.descricaoProblema.replaceFirst(RegExp(r'=== FRENTE BANCADA \[[A-Z]+\]'), '=== FRENTE BANCADA [CONCLUIDA]');
                            final f2 = CicloOSHelper.parsearFrentesParalelas(os.descricaoProblema);
                            ambasConcluidas = !f2.bancadaAtiva && !f2.ruaAtiva;
                            os.status = ambasConcluidas ? CicloOSStatus.aguardandoEscritorio : CicloOSStatus.executadoParcial;
                          } else {
                            os.status = CicloOSStatus.aguardandoEscritorio;
                          }
                          os.visualizadoPeloTecnico = false;
                        });

                        if (ehParaleloAtivo) {
                          ambasConcluidas = await ServicoOS.concluirFrenteParalela(
                            id: os.id,
                            numeroOS: os.numeroOS,
                            frente: 'BANCADA',
                            laudoFrente: "[BANCADA - ${widget.usuarioLogado.nome}]: $txt",
                            equipamentos: os.equipamentos,
                          );
                        } else {
                          await ServicoOS.atualizarCicloOS(
                            id: os.id,
                            numeroOS: os.numeroOS,
                            novoStatus: CicloOSStatus.aguardandoEscritorio,
                            observacaoTecnico: "[BANCADA - ${widget.usuarioLogado.nome}]: $txt",
                            visualizadoPeloTecnico: false,
                            equipamentos: os.equipamentos,
                          );
                        }

                        try {
                          await ServicoNotificacaoOneSignal.enviarNotificacaoDevolutivaOS(
                            numeroOS: os.numeroOS,
                            cliente: os.cliente,
                            tecnicoNome: widget.usuarioLogado.nome,
                          );
                        } catch (_) {}

                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              backgroundColor: ambasConcluidas ? Colors.green : Colors.purple,
                              content: Text(
                                ambasConcluidas
                                    ? '✅ O.S. #${os.numeroOS} enviada para Gerir Ciclo de O.S.!'
                                    : '⏳ Bancada concluída! Status: Executado Parcial (aguardando Rua).',
                              ),
                            ),
                          );
                        }
                      } catch (e) {
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro ao enviar: $e')),
                          );
                        }
                      } finally {
                        if (ctx.mounted) setD(() => enviando = false);
                      }
                    },
            ),
          ],
        ),
      ),
    );
  }

  void _abrirDetalhesOS(OrdemServico os) {
    final bool ehGestor = widget.usuarioLogado.isMaster || widget.usuarioLogado.isSenior;
    final sec = CicloOSHelper.parsearDescricao(os.descricaoProblema, ocultarValores: !ehGestor);
    final frentes = CicloOSHelper.parsearFrentesParalelas(os.descricaoProblema, ocultarValores: !ehGestor);
    final escopoBancadaVisivel = frentes.temFrenteBancada ? frentes.escopoBancada : sec.etapaCorpo;
    final obsVisivel = (os.observacaoTecnico ?? '').trim().isNotEmpty
        ? (ehGestor ? os.observacaoTecnico!.trim() : CicloOSHelper.ocultarValoresParaTecnico(os.observacaoTecnico!))
        : '';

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
                    Text("O.S. #${os.numeroOS}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Colors.orangeAccent)),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: Colors.orangeAccent.withOpacity(0.2), borderRadius: BorderRadius.circular(6)),
                      child: Text(os.status.toUpperCase(), style: const TextStyle(color: Colors.orangeAccent, fontSize: 10, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(os.cliente, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: corTextoClaro)),
                if (os.telefone.isNotEmpty) Text("📞 ${os.telefone}", style: const TextStyle(fontSize: 12.5, color: corCianoSuave)),
                if (os.endereco.isNotEmpty) Text("📍 ${os.endereco}", style: const TextStyle(fontSize: 12, color: Colors.grey)),
                Text(
                  "👤 Técnico Bancada: ${frentes.tecBancada.isNotEmpty ? frentes.tecBancada : os.tecnicoDesignado}",
                  style: const TextStyle(fontSize: 12.5, color: corVerdeWhats, fontWeight: FontWeight.bold),
                ),
                const Divider(color: Colors.white24, height: 20),
                                if (os.equipamentos.isNotEmpty) ...[
                  SecaoEquipamentosOS(
                    equipamentos: os.equipamentos,
                    podeEditar: false,
                    exibirValores: ehGestor,
                    onAlterar: (_) async {},
                  ),
                  const SizedBox(height: 10),
                ],
                const Text("Solicitação / Parecer:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: corCianoEletrico)),
                const SizedBox(height: 4),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: const Color(0x33000000), borderRadius: BorderRadius.circular(8)),
                  child: Text(sec.solicitacaoInicial, style: const TextStyle(fontSize: 12.5, color: corTextoClaro)),
                ),
                if (sec.itensPecas.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text("Peças & Serviços:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: corCianoEletrico)),
                  const SizedBox(height: 4),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: const Color(0xFF142030), borderRadius: BorderRadius.circular(8)),
                    child: Text(sec.itensPecas.map((e) => "• $e").join('\n'), style: const TextStyle(fontSize: 12, color: corTextoClaro)),
                  ),
                ],
                if (escopoBancadaVisivel.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text("Escopo da Bancada:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.amberAccent)),
                  const SizedBox(height: 4),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: Colors.amberAccent.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
                    child: Text(escopoBancadaVisivel, style: const TextStyle(fontSize: 12.5, color: corTextoClaro)),
                  ),
                ],
                if (obsVisivel.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text("Laudo / Peças da Bancada:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: corVerdeWhats)),
                  const SizedBox(height: 4),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: const Color(0x2625D366), borderRadius: BorderRadius.circular(8)),
                    child: Text(obsVisivel, style: const TextStyle(fontSize: 12.5, color: corVerdeWhats)),
                  ),
                ],
                const SizedBox(height: 16),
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

  @override
  Widget build(BuildContext context) {
    final bool ehGestor = widget.usuarioLogado.isMaster || widget.usuarioLogado.isSenior;
    final titulo = _modoGeral ? 'Oficina (Visão Geral da Bancada)' : 'Oficina (Minha Bancada)';

    return Scaffold(
      body: Column(
        children: [
          BannerOSPrime(
            subtituloTela: titulo,
            exibirBotaoVoltar: true,
            acaoDireita: ehGestor
                ? InkWell(
                    onTap: () => setState(() => _modoGeral = !_modoGeral),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: _modoGeral ? Colors.orangeAccent.withOpacity(0.25) : corCianoEletrico.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: _modoGeral ? Colors.orangeAccent : corCianoEletrico, width: 1.2),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(_modoGeral ? Icons.person : Icons.groups_rounded, size: 14, color: _modoGeral ? Colors.orangeAccent : corCianoEletrico),
                          const SizedBox(width: 5),
                          Text(
                            _modoGeral ? 'Minha Bancada' : 'Ver Geral',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: _modoGeral ? Colors.orangeAccent : corCianoEletrico),
                          ),
                        ],
                      ),
                    ),
                  )
                : null,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _chipStatus('Bancada', '🛠️ Em Bancada', Colors.orangeAccent),
                  const SizedBox(width: 6),
                  _chipStatus('NoCiclo', '🟠 No Ciclo / Parcial', Colors.amberAccent),
                  const SizedBox(width: 6),
                  _chipStatus('Faturadas', '🟢 Faturadas', corVerdeWhats),
                  if (_modoGeral) ...[
                    const SizedBox(width: 6),
                    _chipStatus('Todas', 'Todas', corCianoEletrico),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Row(
              children: [
                if (_modoGeral) ...[
                  Expanded(
                    flex: 5,
                    child: DropdownButtonFormField<String>(
                      value: (_filtroTecnico == 'Todos' || _tecnicos.any((t) => t.nome == _filtroTecnico)) ? _filtroTecnico : 'Todos',
                      dropdownColor: corCardFundo,
                      decoration: const InputDecoration(
                        labelText: 'Funcionário',
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      ),
                      items: [
                        const DropdownMenuItem(value: 'Todos', child: Text('Todos', style: TextStyle(fontSize: 12))),
                        ..._tecnicos.map((t) => DropdownMenuItem(value: t.nome, child: Text(t.nome, style: const TextStyle(fontSize: 12)))),
                      ],
                      onChanged: (v) => setState(() => _filtroTecnico = v ?? 'Todos'),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  flex: 5,
                  child: TextField(
                    decoration: const InputDecoration(
                      hintText: 'Buscar O.S, cliente...',
                      prefixIcon: Icon(Icons.search, size: 16, color: corCianoEletrico),
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    ),
                    onChanged: (v) => setState(() => _filtroTexto = v.toLowerCase()),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: _stream,
              builder: (context, snap) {
                List<OrdemServico> todos = [];
                if (snap.hasData && snap.data!.isNotEmpty) {
                  todos = snap.data!.map((m) => OrdemServico.fromMap(m)).toList();
                  ServicoOS.salvarLocal(todos);
                } else {
                  todos = _listaOffline;
                }
                final meuNome = widget.usuarioLogado.nome.trim().toLowerCase();
                final meuUser = widget.usuarioLogado.usuario.trim().toLowerCase().replaceAll('@', '');

                final filtrados = todos.where((os) {
                  final st = os.status.trim().toLowerCase();
                  if (st.contains('cancel') || st.contains('exclu')) return false;
                  final frentes = CicloOSHelper.parsearFrentesParalelas(os.descricaoProblema);
                  final tec = os.tecnicoDesignado.trim().toLowerCase().replaceAll('@', '');
                  final tecB = frentes.tecBancada.trim().toLowerCase().replaceAll('@', '');

                  if (!_modoGeral) {
                    final bool ehMeu = frentes.temFrenteBancada
                        ? (tecB == meuUser || tecB == meuNome)
                        : (tec == meuUser || tec == meuNome);
                    if (!ehMeu) return false;
                  } else {
                    if (_filtroTecnico != 'Todos') {
                      final selLower = _filtroTecnico.trim().toLowerCase();
                      final userDoTec = _tecnicos
                          .where((t) => t.nome.trim().toLowerCase() == selLower)
                          .map((t) => t.usuario.trim().toLowerCase().replaceAll('@', ''))
                          .toList();
                      final matchTec = tec == selLower || userDoTec.contains(tec);
                      final matchTecB = tecB.isNotEmpty && (tecB == selLower || userDoTec.contains(tecB));
                      if (!matchTec && !matchTecB) return false;
                    }
                  }

                  if (_filtroStatus == 'Bancada') {
                    final bool ehBancada = st == 'em reparo de bancada' ||
                        (st.contains('bancada') && !st.contains('+')) ||
                        st.contains('oficina') ||
                        frentes.bancadaAtiva;
                    if (!ehBancada) return false;
                  } else if (_filtroStatus == 'NoCiclo') {
                    final bool ehParcialBancadaConcluida = frentes.bancadaConcluida && (st == 'executado parcial' || st.contains('parcial'));
                    if (!ehParcialBancadaConcluida &&
                        !st.contains('escritório') &&
                        !st.contains('escritorio') &&
                        !st.contains('orçamento') &&
                        !st.contains('orcamento') &&
                        !st.contains('aguardando faturamento')) {
                      return false;
                    }
                  } else if (_filtroStatus == 'Faturadas') {
                    if (!st.contains('faturad') && st != 'concluída' && st != 'concluida') return false;
                  }

                  if (_filtroTexto.isNotEmpty) {
                    final c = os.cliente.toLowerCase();
                    final n = os.numeroOS.toLowerCase();
                    final d = os.descricaoProblema.toLowerCase();
                    return c.contains(_filtroTexto) || n.contains(_filtroTexto) || d.contains(_filtroTexto);
                  }
                  return true;
                }).toList();

                if (filtrados.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('Nenhuma O.S. encontrada para este filtro na oficina.', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey, fontSize: 13)),
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: filtrados.length,
                  itemBuilder: (_, i) {
                    final os = filtrados[i];
                    final st = os.status.trim().toLowerCase();
                    final sec = CicloOSHelper.parsearDescricao(os.descricaoProblema, ocultarValores: !ehGestor);
                    final frentes = CicloOSHelper.parsearFrentesParalelas(os.descricaoProblema, ocultarValores: !ehGestor);
                    final escopoBancadaVisivel = frentes.temFrenteBancada ? frentes.escopoBancada : sec.etapaCorpo;
                    final obsVisivel = (os.observacaoTecnico ?? '').trim().isNotEmpty
                        ? (ehGestor ? os.observacaoTecnico!.trim() : CicloOSHelper.ocultarValoresParaTecnico(os.observacaoTecnico!))
                        : '';

                    final bool ehFaturadaGeral = st == 'faturada' || st == 'faturado';
                    final bool ehParcialConcluido = frentes.bancadaConcluida && st.contains('parcial');
                    final bool enviadoCiclo = ehParcialConcluido ||
                        st.contains('escritório') ||
                        st.contains('escritorio') ||
                        st.contains('orçamento') ||
                        st.contains('orcamento') ||
                        st.contains('faturamento');
                    final bool bloqueadoEdicao = (!ehGestor && enviadoCiclo) || ehFaturadaGeral;
                    final bool podeEnviarCiclo = st == 'em reparo de bancada' ||
                        (st.contains('bancada') && !st.contains('+')) ||
                        st.contains('oficina') ||
                        frentes.bancadaAtiva;

                    final String labelBadge = frentes.bancadaAtiva && frentes.ruaAtiva
                        ? '2 FRENTES (BANCADA ATIVA)'
                        : (ehParcialConcluido ? 'PARCIAL (AGUARDANDO RUA)' : os.status.toUpperCase());

                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      child: InkWell(
                        onTap: () => _abrirDetalhesOS(os),
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text("O.S. #${os.numeroOS}", style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.orangeAccent, fontSize: 13)),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: (frentes.temFrentesParalelas ? Colors.purpleAccent : Colors.orangeAccent).withOpacity(0.18),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      labelBadge,
                                      style: TextStyle(color: frentes.temFrentesParalelas ? Colors.purpleAccent : Colors.orangeAccent, fontSize: 9.5, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(os.cliente, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5, color: corTextoClaro)),
                              Text(
                                "👤 Técnico: ${frentes.tecBancada.isNotEmpty ? frentes.tecBancada : os.tecnicoDesignado}",
                                style: const TextStyle(fontSize: 11.5, color: corCianoSuave, fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 6),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(color: const Color(0x33000000), borderRadius: BorderRadius.circular(6)),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (os.equipamentos.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(bottom: 4),
                                        child: Text("⚙️ ${os.equipamentos.map((e) => '${e.tipo} ${e.marca}'.trim()).join(' | ')}", style: const TextStyle(fontSize: 10.5, color: corCianoSuave, fontWeight: FontWeight.bold)),
                                      ),
                                    Text(sec.solicitacaoInicial, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: corTextoClaro)),
                                    if (sec.itensPecas.isNotEmpty && !frentes.temFrenteBancada) ...[
                                      const Divider(height: 10, color: Colors.white12),
                                      const Text("Peças / Serviços:", style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                                      Text(sec.itensPecas.map((e) => "• $e").join('\n'), maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: corTextoClaro)),
                                    ],
                                    if (escopoBancadaVisivel.isNotEmpty) ...[
                                      const Divider(height: 10, color: Colors.white12),
                                      const Text("🛠️ Escopo Bancada:", style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Colors.amberAccent)),
                                      Text(escopoBancadaVisivel, maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: Colors.white70)),
                                    ],
                                  ],
                                ),
                              ),
                                                            const SizedBox(height: 8),
                              SecaoEquipamentosOS(
                                equipamentos: os.equipamentos,
                                podeEditar: !bloqueadoEdicao,
                                exibirValores: ehGestor,
                                onAlterar: (atualizados) async {
                                  setState(() {
                                    os.equipamentos = atualizados;
                                  });
                                  await ServicoOS.atualizarCicloOS(
                                    id: os.id,
                                    numeroOS: os.numeroOS,
                                    novoStatus: os.status,
                                    equipamentos: atualizados,
                                  );
                                },
                              ),
                              if (obsVisivel.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(color: const Color(0x2625D366), borderRadius: BorderRadius.circular(6)),
                                  child: Text("Peças / Laudo: $obsVisivel", maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: corVerdeWhats)),
                                ),
                              ],
                              const Divider(height: 16),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                alignment: WrapAlignment.end,
                                children: [
                                  if (bloqueadoEdicao)
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        side: BorderSide(color: Colors.grey.shade700),
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      ),
                                      icon: const Icon(Icons.lock_rounded, size: 13, color: Colors.grey),
                                      label: Text(
                                        ehFaturadaGeral ? 'Bloqueado (Faturada)' : 'Bloqueado (Em Gerir Ciclo)',
                                        style: const TextStyle(fontSize: 10.5, color: Colors.grey, fontWeight: FontWeight.bold),
                                      ),
                                      onPressed: () {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(
                                            backgroundColor: Colors.orangeAccent,
                                            content: Text('🔒 O.S. já encaminhada para o Ciclo / Faturada.'),
                                          ),
                                        );
                                      },
                                    )
                                  else
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        side: const BorderSide(color: corCianoEletrico),
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      ),
                                      icon: const Icon(Icons.edit_note_rounded, size: 14, color: corCianoEletrico),
                                      label: const Text('Editar Peças / Laudo', style: TextStyle(fontSize: 10.5, color: corCianoEletrico, fontWeight: FontWeight.bold)),
                                      onPressed: () => _modalEditarLaudoPecas(os),
                                    ),
                                  if (podeEnviarCiclo)
                                    ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.orangeAccent,
                                        foregroundColor: Colors.black,
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      ),
                                      icon: const Icon(Icons.alt_route_rounded, size: 14),
                                      label: const Text('Enviar para Gerir Ciclo de O.S.', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                                      onPressed: () => _modalEnviarParaGerirCiclo(os),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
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

  Widget _chipStatus(String id, String rotulo, Color cor) {
    final sel = _filtroStatus == id;
    return InkWell(
      onTap: () => setState(() => _filtroStatus = id),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
        decoration: BoxDecoration(
          color: sel ? cor.withOpacity(0.22) : corCardFundo,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: sel ? cor : Colors.white12, width: sel ? 1.4 : 1),
        ),
        child: Text(rotulo, style: TextStyle(color: sel ? cor : Colors.grey, fontWeight: FontWeight.bold, fontSize: 11)),
      ),
    );
  }
}