import 'package:intl/intl.dart';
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
    final sec = CicloOSHelper.parsearDescricao(os.descricaoProblema);
    final bool ehParaleloAtivo = frentes.temFrenteBancada && frentes.bancadaAtiva;

    // Lista de itens do escopo da bancada (ou geral) para selecao de execucao parcial diaria
    final List<ItemEscopoExecucao> itensDisponiveis = frentes.temFrenteBancada
        ? List<ItemEscopoExecucao>.from(frentes.itensBancada)
        : List<ItemEscopoExecucao>.from(sec.itensEstruturados);

    final Set<int> itensMarcadosHoje = {};
    for (int i = 0; i < itensDisponiveis.length; i++) {
      if (itensDisponiveis[i].concluido) {
        itensMarcadosHoje.add(i);
      }
    }

    final obsLimpaAtual = CicloOSHelper.limparObservacaoTecnico(os.observacaoTecnico);
    final obsCtrl = TextEditingController();
    bool enviando = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final int totalItens = itensDisponiveis.length;
          final int concluidosAgora = itensMarcadosHoje.length;
          final bool todosMarcados = totalItens > 0 && concluidosAgora == totalItens;

          return AlertDialog(
            backgroundColor: corCardFundo,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Colors.orangeAccent, width: 1.5)),
            title: Row(
              children: [
                const Icon(Icons.alt_route_rounded, color: Colors.orangeAccent, size: 24),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Despachar Bancada para Torre (${os.numeroOS})',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 580,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text("Cliente: ${os.cliente}", style: const TextStyle(color: corCianoSuave, fontSize: 13, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Text(
                      ehParaleloAtivo && frentes.ruaAtiva
                          ? "⚡ Execução simultânea com a Rua. Marque abaixo os itens concluídos hoje na bancada:"
                          : "Marque abaixo as peças e serviços que você executou na bancada até hoje:",
                      style: const TextStyle(color: Colors.white70, fontSize: 11),
                    ),
                    const SizedBox(height: 10),

                    // LISTA DE ITENS COM CHECKBOXES PARA LIBERACAO PARCIAL DIARIA
                    if (itensDisponiveis.isNotEmpty) ...[
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFF142030),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.orangeAccent.withOpacity(0.4)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Text(
                                  "ITENS / PEÇAS DO ESCOPO DA BANCADA:",
                                  style: TextStyle(color: Colors.orangeAccent, fontSize: 11, fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  "$concluidosAgora de $totalItens concluídos",
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.bold,
                                    color: todosMarcados ? corVerdeWhats : Colors.amberAccent,
                                  ),
                                ),
                              ],
                            ),
                            const Divider(color: Colors.white12, height: 12),
                            ...itensDisponiveis.asMap().entries.map((entry) {
                              final idx = entry.key;
                              final item = entry.value;
                              final marcado = itensMarcadosHoje.contains(idx);

                              return CheckboxListTile(
                                dense: true,
                                visualDensity: VisualDensity.compact,
                                contentPadding: EdgeInsets.zero,
                                activeColor: corVerdeWhats,
                                checkColor: Colors.black,
                                value: marcado,
                                title: Text(
                                  item.descricao,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: marcado ? corVerdeWhats : corTextoClaro,
                                    fontWeight: marcado ? FontWeight.bold : FontWeight.normal,
                                    decoration: marcado ? TextDecoration.lineThrough : null,
                                  ),
                                ),
                                subtitle: item.concluido && item.dataConclusao.isNotEmpty
                                    ? Text("Já executado em ${item.dataConclusao} (${item.tecnicoConclusao})", style: const TextStyle(fontSize: 9.5, color: Colors.grey))
                                    : null,
                                onChanged: (v) {
                                  setD(() {
                                    if (v == true) {
                                      itensMarcadosHoje.add(idx);
                                    } else {
                                      itensMarcadosHoje.remove(idx);
                                    }
                                  });
                                },
                              );
                            }),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],

                    TextField(
                      controller: obsCtrl,
                      minLines: 3,
                      maxLines: 5,
                      decoration: const InputDecoration(
                        labelText: 'Laudo / Relatório do que foi feito hoje *',
                        hintText: 'Descreva os serviços realizados, peças trocadas ou testes efetuados...',
                        alignLabelWithHint: true,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: (todosMarcados ? corVerdeWhats : Colors.amber).withOpacity(0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        children: [
                          Icon(todosMarcados ? Icons.check_circle : Icons.pending_actions, size: 16, color: todosMarcados ? corVerdeWhats : Colors.amberAccent),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              todosMarcados
                                  ? "Todos os itens foram marcados! A bancada será finalizada integralmente."
                                  : "Liberação parcial: os itens desmarcados continuarão pendentes para amanhã.",
                              style: TextStyle(color: todosMarcados ? corVerdeWhats : Colors.amberAccent, fontSize: 10.5, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: enviando ? null : () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.orangeAccent, foregroundColor: Colors.black),
                icon: enviando
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2))
                    : const Icon(Icons.send_rounded, size: 16),
                label: Text(
                  todosMarcados ? 'Concluir Bancada e Enviar à Torre' : 'Enviar Parcial à Torre de Controle',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5),
                ),
                onPressed: enviando
                    ? null
                    : () async {
                        final txtHoje = obsCtrl.text.trim();
                        if (txtHoje.isEmpty && itensMarcadosHoje.isEmpty) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Marque itens executados ou digite o relatório!')),
                          );
                          return;
                        }

                        setD(() => enviando = true);
                        try {
                          final agoraFmt = DateFormat('dd/MM HH:mm').format(DateTime.now());
                          final nomeTec = widget.usuarioLogado.nome;

                          // Atualiza lista de itens com status de execucao
                          final List<ItemEscopoExecucao> itensAtualizados = [];
                          for (int i = 0; i < itensDisponiveis.length; i++) {
                            final it = itensDisponiveis[i];
                            final marcouHoje = itensMarcadosHoje.contains(i);
                            if (marcouHoje) {
                              it.concluido = true;
                              if (it.dataConclusao.isEmpty) it.dataConclusao = agoraFmt;
                              if (it.tecnicoConclusao.isEmpty) it.tecnicoConclusao = nomeTec;
                            } else {
                              it.concluido = false;
                              it.dataConclusao = '';
                              it.tecnicoConclusao = '';
                            }
                            itensAtualizados.add(it);
                          }

                          final bool bancada100 = itensAtualizados.isEmpty || itensAtualizados.every((i) => i.concluido);
                          final String statusFrenteBancada = bancada100 ? 'CONCLUIDA' : 'PARCIAL';

                          // Reconstroi descricao com marcadores [x] / [ ] (paralela ou frente unica) preservando tags ocultas
                          String novaDescProblema = os.descricaoProblema;
                          if (frentes.temFrenteBancada) {
                            final linhasEscB = itensAtualizados.map((i) => '• ${i.formatarParaTexto()}').toList();
                            novaDescProblema = CicloOSHelper.montarDescricaoParalela(
                              descricaoAtual: os.descricaoProblema,
                              tecBancada: frentes.tecBancada,
                              itensBancada: linhasEscB,
                              instrucoesBancada: frentes.escopoBancada.split('Instruções:').last.trim(),
                              tecRua: frentes.tecRua,
                              prioridadeRua: frentes.prioridadeRua,
                              itensRua: frentes.itensRua.map((i) => '• ${i.formatarParaTexto()}').toList(),
                              instrucoesRua: frentes.escopoRua.split('Instruções:').last.trim(),
                              statusBancada: statusFrenteBancada,
                              statusRua: frentes.statusRua.isNotEmpty ? frentes.statusRua : 'PENDENTE',
                            );
                          } else if (itensAtualizados.isNotEmpty) {
                            novaDescProblema = CicloOSHelper.montarDescricaoEstruturada(
                              solicitacaoInicial: sec.solicitacaoInicial,
                              itensPecas: itensAtualizados.map((i) => i.formatarParaTexto()).toList(),
                              etapaTitulo: sec.etapaTitulo.isNotEmpty ? sec.etapaTitulo : 'BANCADA / OFICINA',
                              etapaCorpo: sec.etapaCorpo,
                            );
                          }
                          novaDescProblema = CicloOSHelper.preservarTagsOcultas(os.descricaoProblema, novaDescProblema);

                          // Monta historico de laudos limpo (sem tags de sistema)
                          final List<String> laudosHistorico = [];
                          if (obsLimpaAtual.isNotEmpty) {
                            for (final l in obsLimpaAtual.split('\n')) {
                              final lLimpa = CicloOSHelper.limparObservacaoTecnico(l);
                              if (lLimpa.isNotEmpty) laudosHistorico.add(lLimpa);
                            }
                          }
                          final resumoProgresso = totalItens > 0 ? ' ($concluidosAgora/$totalItens itens)' : '';
                          final resumoEnvio = '${txtHoje.isNotEmpty ? txtHoje : (bancada100 ? "Bancada concluída" : "Execução parcial na bancada")}$resumoProgresso';

                          laudosHistorico.add("[$agoraFmt - BANCADA ($nomeTec)]: $resumoEnvio");
                          final novaObs = laudosHistorico.join('\n');

                          final f2 = CicloOSHelper.parsearFrentesParalelas(novaDescProblema);
                          final bool ambasConcluidas = f2.temFrentesParalelas
                              ? (f2.bancadaConcluida && f2.ruaConcluida)
                              : bancada100;

                          final String novoStatusOS = ambasConcluidas
                              ? CicloOSStatus.aguardandoEscritorio
                              : CicloOSStatus.executadoParcial;

                          setState(() {
                            os.descricaoProblema = novaDescProblema;
                            os.observacaoTecnico = novaObs;
                            os.status = novoStatusOS;
                            os.visualizadoPeloTecnico = false;
                          });

                          await ServicoOS.atualizarCicloOS(
                            id: os.id,
                            numeroOS: os.numeroOS,
                            novoStatus: novoStatusOS,
                            descricaoProblema: novaDescProblema,
                            observacaoTecnico: novaObs,
                            visualizadoPeloTecnico: false,
                            equipamentos: os.equipamentos,
                          );

                          try {
                            await ServicoNotificacaoOneSignal.enviarNotificacaoDevolutivaOS(
                              numeroOS: os.numeroOS,
                              cliente: os.cliente,
                              tecnicoNome: nomeTec,
                            );
                          } catch (_) {}

                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                backgroundColor: bancada100 ? Colors.green : Colors.purple,
                                content: Text(
                                  bancada100
                                      ? "✅ Bancada 100% concluída e despachada para a Torre!"
                                      : "⏳ Liberação parcial da bancada enviada à Torre! (${concluidosAgora}/${totalItens} itens)",
                                ),
                              ),
                            );
                          }
                        } catch (e) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro ao enviar: $e')));
                          }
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

  // ============================================================================
  // TELA CHEIA RESPONSIVA DE DETALHES DA O.S. (APP & WEB) COM LIMPEZA VISUAL TOTAL
  // ============================================================================
  void _abrirDetalhesOS(OrdemServico os) {
    final bool ehGestor = widget.usuarioLogado.isMaster || widget.usuarioLogado.isSenior;
    final sec = CicloOSHelper.parsearDescricao(os.descricaoProblema, ocultarValores: !ehGestor);
    final frentes = CicloOSHelper.parsearFrentesParalelas(os.descricaoProblema, ocultarValores: !ehGestor);
    final escopoBancadaVisivel = frentes.temFrenteBancada ? frentes.escopoBancada : sec.etapaCorpo;

    // Limpeza rigorosa: NUNCA exibe [ORC_CLOUD], [FIN_JSON] ou JSONs vazados
    final obsLimpa = CicloOSHelper.limparObservacaoTecnico(os.observacaoTecnico);
    final obsVisivel = ehGestor ? obsLimpa : CicloOSHelper.ocultarValoresParaTecnico(obsLimpa);

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: const Color(0xFF0B111E),
          appBar: AppBar(
            backgroundColor: corCardFundo,
            elevation: 1,
            title: Text("O.S. #${os.numeroOS} • Detalhes da Bancada", style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: corCianoEletrico)),
            actions: [
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: Colors.orangeAccent.withOpacity(0.2), borderRadius: BorderRadius.circular(6)),
                child: Text(os.status.toUpperCase(), style: const TextStyle(color: Colors.orangeAccent, fontSize: 11, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          body: Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 1000),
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
                            Text(os.cliente, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: corTextoClaro)),
                            const SizedBox(height: 4),
                            if (os.telefone.isNotEmpty) Text("📞 Telefone: ${os.telefone}", style: const TextStyle(fontSize: 12.5, color: corCianoSuave)),
                            if (os.endereco.isNotEmpty) Text("📍 Endereço: ${os.endereco}", style: const TextStyle(fontSize: 12, color: Colors.grey)),
                            const SizedBox(height: 4),
                            Text(
                              "🔧 Técnico da Bancada: ${frentes.tecBancada.isNotEmpty ? frentes.tecBancada : os.tecnicoDesignado}",
                              style: const TextStyle(fontSize: 12.5, color: corVerdeWhats, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),

                    if (os.equipamentos.isNotEmpty) ...[
                      SecaoEquipamentosOS(
                        equipamentos: os.equipamentos,
                        podeEditar: false,
                        exibirValores: ehGestor,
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
                            const Text("Solicitação / Parecer Inicial:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corCianoEletrico)),
                            const SizedBox(height: 6),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(color: const Color(0x33000000), borderRadius: BorderRadius.circular(8)),
                              child: Text(sec.solicitacaoInicial.isNotEmpty ? sec.solicitacaoInicial : 'Sem descrição inicial.', style: const TextStyle(fontSize: 12.5, color: corTextoClaro)),
                            ),
                            if (sec.itensPecas.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              const Text("Peças & Serviços (Deduplicados):", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corCianoEletrico)),
                              const SizedBox(height: 6),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(color: const Color(0xFF142030), borderRadius: BorderRadius.circular(8)),
                                child: Text(sec.itensPecas.map((e) => "• $e").join('\n'), style: const TextStyle(fontSize: 12, color: corTextoClaro)),
                              ),
                            ],
                            if (escopoBancadaVisivel.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              const Text("🛠️ Escopo da Bancada:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.amberAccent)),
                              const SizedBox(height: 6),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(color: Colors.amberAccent.withOpacity(0.08), borderRadius: BorderRadius.circular(8)),
                                child: Text(escopoBancadaVisivel, style: const TextStyle(fontSize: 12.5, color: corTextoClaro)),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),

                    // HISTORICO LIMPO DE LAUDOS (SEM NENHUM VAZAMENTO DE JSON)
                    if (obsVisivel.isNotEmpty) ...[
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
                                  Text("Histórico de Laudos & Peças da Bancada:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corVerdeWhats)),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(color: const Color(0x2625D366), borderRadius: BorderRadius.circular(8)),
                                child: Text(obsVisivel, style: const TextStyle(fontSize: 12.5, height: 1.4, color: corTextoClaro)),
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
  }  @override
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
                        (!frentes.temFrenteBancada && st.contains('parcial')) ||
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
                    final rawObsLimpa = CicloOSHelper.limparObservacaoTecnico(os.observacaoTecnico).replaceAll(RegExp(r'Itens executados:[^|\r\n]*\|\s*', caseSensitive: false), '');
                    final obsVisivel = ehGestor ? rawObsLimpa : CicloOSHelper.ocultarValoresParaTecnico(rawObsLimpa);

                    final bool ehFaturadaGeral = st == 'faturada' || st == 'faturado';
                    final bool ehParcialConcluido = frentes.bancadaConcluida && st.contains('parcial');
                    final bool enviadoCiclo = ehParcialConcluido ||
                        st.contains('escritório') ||
                        st.contains('escritorio') ||
                        st.contains('orçamento') ||
                        st.contains('orcamento') ||
                        st.contains('faturamento');
                    final bool bloqueadoEdicao = (!ehGestor && enviadoCiclo) || ehFaturadaGeral;
                    final bool ehBancadaParcial = (frentes.temFrenteBancada && frentes.statusBancada == 'PARCIAL') ||
                        (!frentes.temFrenteBancada && st.contains('parcial') && !frentes.bancadaConcluida);
                    final bool podeEnviarCiclo = st == 'em reparo de bancada' ||
                        (st.contains('bancada') && !st.contains('+')) ||
                        st.contains('oficina') ||
                        ehBancadaParcial ||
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
                                      label: Text(ehBancadaParcial ? 'Continuar Bancada / Despachar' : 'Enviar para Gerir Ciclo de O.S.', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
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