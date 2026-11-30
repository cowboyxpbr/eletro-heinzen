import 'package:intl/intl.dart';
import '../modulo_documentos.dart';
// ============================================================================
// OFICINA PRIME: AÃ‡Ã•ES DE BANCADA, EDIÃ‡ÃƒO DE PEÃ‡AS, TRAVA DE ORÃ‡AMENTO E DESPACHO
// lib/screens/oficina_page.dart (VERSÃƒO OFICIAL COM AÃ‡Ã•ES)
// ============================================================================

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../app_base.dart';
import '../models/os_model.dart';
import 'os_admin_page.dart';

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

  @override
  void initState() {
    super.initState();
    _stream = Supabase.instance.client
        .from('ordens_servico')
        .stream(primaryKey: ['id'])
        .order('id', ascending: false);

    final ehGestor = widget.usuarioLogado.isMaster || widget.usuarioLogado.isSenior;
    if (ehGestor) {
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

  // 1. MODAL: EDITAR LAUDO E LISTAR PEÃ‡AS PARA O ORÃ‡AMENTO
  void _modalEditarLaudoPecas(OrdemServico os) {
    final laudoCtrl = TextEditingController(text: os.observacaoTecnico ?? '');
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
                child: Text('Laudo da Bancada & PeÃ§as (${os.numeroOS})', style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: Colors.white)),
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
                const Text("Descreva o que foi averiguado na bancada e liste as peÃ§as/serviÃ§os que o escritÃ³rio deve colocar no orÃ§amento:", style: TextStyle(color: Colors.grey, fontSize: 11)),
                const SizedBox(height: 8),
                TextField(
                  controller: laudoCtrl,
                  minLines: 4,
                  maxLines: 8,
                  decoration: const InputDecoration(
                    labelText: 'Itens / PeÃ§as / DiagnÃ³stico da Oficina *',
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
                        final idNum = int.tryParse(os.id.toString()) ?? os.id;
                        try {
                          await Supabase.instance.client.from('ordens_servico').update({
                            'observacao_tecnico': txt,
                          }).eq('id', idNum!);
                        } catch (_) {
                          await Supabase.instance.client.from('ordens_servico').update({
                            'observacao_tecnico': txt,
                          }).eq('numero_os', os.numeroOS);
                        }
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(backgroundColor: Colors.green, content: Text('âœ… Laudo e peÃ§as da bancada salvos com sucesso!')),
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

  // 2. MODAL: ENVIAR DA BANCADA AO ESCRITÃ“RIO
  void _modalEnviarAoEscritorio(OrdemServico os) {
    final obsCtrl = TextEditingController(text: os.observacaoTecnico ?? '');
    bool enviando = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Colors.orangeAccent)),
          title: const Row(
            children: [
              Icon(Icons.send_rounded, color: Colors.orangeAccent, size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text('Enviar da Bancada ao EscritÃ³rio', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold, color: Colors.white)),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("O.S. #${os.numeroOS} â€¢ ${os.cliente}", style: const TextStyle(color: corCianoSuave, fontSize: 13, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                const Text("Confirme as peÃ§as e laudo que o escritÃ³rio usarÃ¡ para orÃ§ar:", style: TextStyle(color: Colors.grey, fontSize: 11)),
                const SizedBox(height: 8),
                TextField(
                  controller: obsCtrl,
                  minLines: 3,
                  maxLines: 6,
                  decoration: const InputDecoration(
                    labelText: 'Laudo / PeÃ§as Apuradas *',
                    hintText: 'Descreva as peÃ§as e tempo estimado...',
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
                  : const Icon(Icons.check_circle_rounded, size: 16),
              label: const Text('Confirmar Envio ao EscritÃ³rio', style: TextStyle(fontWeight: FontWeight.bold)),
              onPressed: enviando
                  ? null
                  : () async {
                      final txt = obsCtrl.text.trim();
                      if (txt.isEmpty) {
                        ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(backgroundColor: Colors.amber, content: Text('âš ï¸ Preencha as peÃ§as / laudo!')));
                        return;
                      }
                                                                  setD(() => enviando = true);
                      try {
                        final idNum = int.tryParse(os.id.toString()) ?? os.id;
                        await supabase.from('ordens_servico').update({
                          'status': 'Concluída',
                          'observacao_tecnico': "[REPARO DE BANCADA]: $txt",
                          'visualizado_pelo_tecnico': false,
                        }).eq('id', idNum!);

                        // Puxa orcamento aprovado para o Faturamento
                        try {
                          double valorFinal = 0.0;
                          String descFinal = "[${os.numeroOS}] [OFICINA/BANCADA]: $txt";

                          try {
                            final orcs = await ServicoOrcamentosSalvos.carregar();
                            for (final o in orcs) {
                              final nOrig = (o['numero_os_origem'] ?? '').toString().trim().toLowerCase();
                              final cOrig = (o['cliente_nome'] ?? '').toString().trim().toLowerCase();
                              if ((nOrig.isNotEmpty && (nOrig == os.numeroOS.trim().toLowerCase() || os.numeroOS.toLowerCase().contains(nOrig))) ||
                                  (cOrig.isNotEmpty && cOrig == os.cliente.trim().toLowerCase())) {
                                if (o['valor_total'] is num && (o['valor_total'] as num) > 0) {
                                  valorFinal = (o['valor_total'] as num).toDouble();
                                }
                                final itensOrc = (o['descricao_itens'] ?? '').toString().trim();
                                if (itensOrc.isNotEmpty) {
                                  descFinal = "[${os.numeroOS}] $itensOrc\n[Oficina: $txt]";
                                }
                                break;
                              }
                            }
                          } catch (_) {}

                          final checar = await supabase.from('servicos').select('id, valor_unitario, descricao').ilike('descricao', '%[${os.numeroOS}]%').maybeSingle();
                          if (checar != null && checar['id'] != null) {
                            final valExist = (checar['valor_unitario'] as num?)?.toDouble() ?? 0.0;
                            if (valExist > 0 && valorFinal == 0.0) {
                              valorFinal = valExist;
                              descFinal = checar['descricao'] ?? descFinal;
                            }
                            await supabase.from('servicos').update({
                              'descricao': descFinal,
                              'valor_unitario': valorFinal,
                              'status': 'Pendente',
                            }).eq('id', checar['id']);
                          } else {
                            await supabase.from('servicos').insert({
                              'cliente': os.cliente,
                              'telefone': os.telefone,
                              'endereco': os.endereco,
                              'descricao': descFinal,
                              'quantidade': 1,
                              'valor_unitario': valorFinal,
                              'status': 'Pendente',
                              'tecnico': os.tecnicoDesignado,
                              'data': DateFormat('dd/MM/yyyy').format(DateTime.now()),
                            });
                          }
                        } catch (_) {}

                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(backgroundColor: Colors.green, content: Text('🚀 O.S. #${os.numeroOS} enviada ao Faturamento com orçamento integrado!')),
                          );
                        }
                      } catch (e) {

                      } catch (e) {

                      } catch (e) {
                        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro: $e')));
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

  // 3. CONCLUIR REPARO NA BANCADA (PÃ³s-aprovaÃ§Ã£o)
  void _modalConcluirReparoBancada(OrdemServico os) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corVerdeWhats)),
        title: const Text('Concluir Reparo de Bancada?', style: TextStyle(color: corVerdeWhats, fontSize: 16, fontWeight: FontWeight.bold)),
        content: Text('Confirma que o equipamento de ${os.cliente} foi reparado, testado e estÃ¡ pronto para entrega/instalaÃ§Ã£o?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white),
            child: const Text('Sim, Concluir Reparo'),
            onPressed: () async {
              try {
                final idNum = int.tryParse(os.id.toString()) ?? os.id;
                final dados = {
                  'status': 'Pronta para Entrega',
                  'visualizado_pelo_tecnico': false,
                };
                try {
                  await Supabase.instance.client.from('ordens_servico').update(dados).eq('id', idNum!);
                } catch (_) {
                  await Supabase.instance.client.from('ordens_servico').update(dados).eq('numero_os', os.numeroOS);
                }
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(backgroundColor: Colors.green, content: Text('âœ… O.S. #${os.numeroOS} marcada como Pronta para Entrega!')),
                  );
                }
              } catch (_) {}
            },
          ),
        ],
      ),
    );
  }

  void _abrirDetalhesOS(OrdemServico os) {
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
                if (os.telefone.isNotEmpty) Text("ðŸ“ž ${os.telefone}", style: const TextStyle(fontSize: 12.5, color: corCianoSuave)),
                if (os.endereco.isNotEmpty) Text("ðŸ“ ${os.endereco}", style: const TextStyle(fontSize: 12, color: Colors.grey)),
                Text("ðŸ‘¤ TÃ©cnico Designado: ${os.tecnicoDesignado}", style: const TextStyle(fontSize: 12.5, color: corVerdeWhats, fontWeight: FontWeight.bold)),
                const Divider(color: Colors.white24, height: 20),
                const Text("Problema / ReclamaÃ§Ã£o:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: corCianoEletrico)),
                const SizedBox(height: 4),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: const Color(0x33000000), borderRadius: BorderRadius.circular(8)),
                  child: Text(os.descricaoProblema, style: const TextStyle(fontSize: 12.5, color: corTextoClaro)),
                ),
                if (os.observacaoTecnico != null && os.observacaoTecnico!.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text("Laudo / ObservaÃ§Ã£o TÃ©cnica:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: corVerdeWhats)),
                  const SizedBox(height: 4),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: const Color(0x2625D366), borderRadius: BorderRadius.circular(8)),
                    child: Text(os.observacaoTecnico!, style: const TextStyle(fontSize: 12.5, color: corVerdeWhats)),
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
    final titulo = _modoGeral ? 'Oficina (VisÃ£o Geral da Empresa)' : 'Oficina (Minha Bancada)';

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
                  _chipStatus('Bancada', 'ðŸ› ï¸ Em Bancada', Colors.orangeAccent),
                  const SizedBox(width: 6),
                  _chipStatus('Executadas', 'ðŸŸ¢ Executadas', corVerdeWhats),
                  if (_modoGeral) ...[
                    const SizedBox(width: 6),
                    _chipStatus('AEnviar', 'ðŸ“‹ A Enviar p/ Oficina', Colors.amberAccent),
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
                      value: _filtroTecnico,
                      dropdownColor: corCardFundo,
                      decoration: const InputDecoration(
                        labelText: 'FuncionÃ¡rio',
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
                final todos = (snap.data ?? []).map((m) => OrdemServico.fromMap(m)).toList();
                final meuNome = widget.usuarioLogado.nome.trim().toLowerCase();
                final meuUser = widget.usuarioLogado.usuario.trim().toLowerCase().replaceAll('@', '');

                final filtrados = todos.where((os) {
                  final st = os.status.trim().toLowerCase();
                  final tec = os.tecnicoDesignado.trim().toLowerCase().replaceAll('@', '');

                  if (!_modoGeral) {
                    final bool ehMeu = (tec == meuUser || tec == meuNome);
                    if (!ehMeu) return false;
                  } else {
                    if (_filtroTecnico != 'Todos' && tec != _filtroTecnico.toLowerCase()) return false;
                  }

                  if (_filtroStatus == 'Bancada') {
                    if (st != 'em reparo de bancada' && !st.contains('bancada')) return false;
                  } else if (_filtroStatus == 'Executadas') {
                    if (!st.contains('entrega') && st != 'pronta para entrega' && !st.contains('concluÃ­d') && !st.contains('concluid')) return false;
                  } else if (_filtroStatus == 'AEnviar') {
                    if (!st.contains('escritÃ³rio') && !st.contains('escritorio') && st != 'aguardando orÃ§amento') return false;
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
                      child: Text('Nenhuma O.S. encontrada para este filtro na bancada.', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey, fontSize: 13)),
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: filtrados.length,
                  itemBuilder: (_, i) {
                    final os = filtrados[i];
                    final st = os.status.trim().toLowerCase();

                    // TRAVA DE SEGURANÃ‡A: Bloqueia se o orÃ§amento jÃ¡ foi emitido pelo escritÃ³rio ou jÃ¡ foi faturada
                    final bool orcamentoEmitidoOuFaturada = st.contains('orÃ§amento') ||
                        st.contains('orcamento') ||
                        st.contains('faturad') ||
                        st == 'faturada' ||
                        st == 'concluÃ­da' ||
                        st == 'concluida';

                    final bool emReparoPronto = st.contains('entrega') || st == 'pronta para entrega';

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
                                    decoration: BoxDecoration(color: Colors.orangeAccent.withOpacity(0.18), borderRadius: BorderRadius.circular(4)),
                                    child: Text(os.status.toUpperCase(), style: const TextStyle(color: Colors.orangeAccent, fontSize: 9.5, fontWeight: FontWeight.bold)),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(os.cliente, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5, color: corTextoClaro)),
                              Text("ðŸ‘¤ TÃ©cnico: ${os.tecnicoDesignado}", style: const TextStyle(fontSize: 11.5, color: corCianoSuave, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 4),
                              Text(os.descricaoProblema, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: corTextoClaro)),

                              if (os.observacaoTecnico != null && os.observacaoTecnico!.trim().isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(color: const Color(0x2625D366), borderRadius: BorderRadius.circular(6)),
                                  child: Text("PeÃ§as / Laudo: ${os.observacaoTecnico}", maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: corVerdeWhats)),
                                ),
                              ],

                              const Divider(height: 16),

                              // ==========================================
                              // BOTÃ•ES DE AÃ‡ÃƒO DA OFICINA
                              // ==========================================
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                alignment: WrapAlignment.end,
                                children: [
                                  // BOTÃƒO EDITAR (COM TRAVA DE CADEADO)
                                  if (orcamentoEmitidoOuFaturada)
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        side: BorderSide(color: Colors.grey.shade700),
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      ),
                                      icon: const Icon(Icons.lock_rounded, size: 13, color: Colors.grey),
                                      label: const Text('Editar (OrÃ§amento Emitido)', style: TextStyle(fontSize: 10.5, color: Colors.grey, fontWeight: FontWeight.bold)),
                                      onPressed: () {
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(
                                            backgroundColor: Colors.orangeAccent,
                                            content: Text('ðŸ”’ Bloqueado: O orÃ§amento desta O.S. jÃ¡ foi emitido pelo escritÃ³rio e nÃ£o pode ser alterado na bancada.'),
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
                                      label: const Text('Editar PeÃ§as / Laudo', style: TextStyle(fontSize: 10.5, color: corCianoEletrico, fontWeight: FontWeight.bold)),
                                      onPressed: () => _modalEditarLaudoPecas(os),
                                    ),

                                  // BOTÃƒO ENVIAR AO ESCRITÃ“RIO
                                  if (!orcamentoEmitidoOuFaturada && !emReparoPronto)
                                    ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.orangeAccent,
                                        foregroundColor: Colors.black,
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                      ),
                                      icon: const Icon(Icons.send_rounded, size: 13),
                                      label: const Text('Enviar ao EscritÃ³rio', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                                      onPressed: () => _modalEnviarAoEscritorio(os),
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
