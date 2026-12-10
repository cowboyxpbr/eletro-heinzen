import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../app_base.dart';
import '../models/os_model.dart';
import '../modulo_cadastros.dart';
import '../servico_licenca_bugs.dart';

class TelaOSFuncionario extends StatefulWidget {
  final UsuarioApp usuarioLogado;
  const TelaOSFuncionario({super.key, required this.usuarioLogado});
  @override
  State<TelaOSFuncionario> createState() => _TelaOSFuncionarioState();
}

class _TelaOSFuncionarioState extends State<TelaOSFuncionario> {
  late final Stream<List<Map<String, dynamic>>> _stream;
  List<OrdemServico> _listaOffline = [];
    final Map<String, String> _mapaDocClientes = {};
  List<DadosCliente> _listaClientesCache = [];
  String _abaSelecionada = 'Ativas';
  bool _popupAberto = false;
  final Set<String> _idsNotificadosNestaSessao = {};

  bool get _ehGestor => widget.usuarioLogado.isMaster || widget.usuarioLogado.isSenior;

  @override
  void initState() {
    super.initState();
    _carregarCacheLocal();
    _carregarDocsClientes();
    _iniciarStream();
  }

  void _iniciarStream() {
    _stream = ServicoLicencaBugs.streamTabelaSegura('ordens_servico', orderBy: 'id', ascending: false);
  }

  Future<void> _carregarDocsClientes() async {
    try {
      final locais = await CacheOffline.carregarClientesLocal();
      _listaClientesCache = locais;
      for (final c in locais) {
        if (c.nome.trim().isNotEmpty && c.documento.trim().isNotEmpty) {
          _mapaDocClientes[c.nome.trim().toLowerCase()] = c.documento.trim();
        }
      }
      final res = await supabase.from('clientes').select().timeout(const Duration(seconds: 8));
      if (res.isNotEmpty) {
        final remotos = (res as List).map((m) => DadosCliente.fromMap(Map<String, dynamic>.from(m))).toList();
        _listaClientesCache = remotos;
        for (final c in remotos) {
          final n = c.nome.trim().toLowerCase();
          final d = c.documento.trim();
          if (n.isNotEmpty && d.isNotEmpty) _mapaDocClientes[n] = d;
        }
      }
      for (final c in res) {
        final n = (c['nome'] ?? '').toString().trim().toLowerCase();
        final d = (c['cpf_cnpj'] ?? '').toString().trim();
        if (n.isNotEmpty && d.isNotEmpty) _mapaDocClientes[n] = d;
      }
      if (mounted) setState(() {});
    } catch (_) {}
  }

  Future<void> _carregarCacheLocal() async {
    try {
      final locais = await ServicoOS.carregarLocal();
      if (mounted && locais.isNotEmpty) {
        setState(() {
          _listaOffline = _filtrarParaMeuUsuario(locais);
        });
      }
    } catch (_) {}
  }

  bool _ehMinhaOSRua(OrdemServico os) {
    final meuLogin = widget.usuarioLogado.usuario.trim().toLowerCase().replaceAll('@', '');
    final meuNome = widget.usuarioLogado.nome.trim().toLowerCase();
    final meuPrimeiroNome = meuNome.isNotEmpty ? meuNome.split(' ').first : '';

    final frentes = CicloOSHelper.parsearFrentesParalelas(os.descricaoProblema);
    final tecBruto = frentes.temFrenteRua ? frentes.tecRua : os.tecnicoDesignado;
    final tec = tecBruto.trim().toLowerCase().replaceAll('@', '');
    if (tec.isEmpty) return false;
    return tec == meuLogin || tec == meuNome || (meuPrimeiroNome.isNotEmpty && tec == meuPrimeiroNome);
  }

  List<OrdemServico> _filtrarParaMeuUsuario(List<OrdemServico> lista) {
    return lista.where(_ehMinhaOSRua).toList();
  }

  Future<void> _abrirMapa(String endereco) async {
    final limpo = endereco.trim();
    if (limpo.isEmpty) return;
    final query = Uri.encodeComponent(limpo);
    final url = Uri.parse("https://www.google.com/maps/search/?api=1&query=$query");
    try {
      if (await canLaunchUrl(url)) {
        await launchUrl(url, mode: LaunchMode.externalApplication);
      } else {
        await launchUrl(url);
      }
    } catch (_) {}
  }

  String? _extrairAtendente(String desc) {
    if (!desc.contains('[Atender no Local:')) return null;
    try {
      return desc.split('[Atender no Local:').last.split(']').first.trim();
    } catch (_) {
      return null;
    }
  }

  String? _extrairFoneAtendente(String desc) {
    final atendente = _extrairAtendente(desc);
    if (atendente == null) return null;
    final nums = atendente.replaceAll(RegExp(r'[^\d]'), '');
    return nums.length >= 8 ? nums : null;
  }

  Future<void> _abrirWhatsAtendente(String telefone, String numOS, {String? nomeContato}) async {
    final limpo = telefone.replaceAll(RegExp(r'[^\d]'), '');
    if (limpo.isEmpty) return;
    final numero = limpo.startsWith('55') ? limpo : '55$limpo';
    final saudacao = nomeContato != null && nomeContato.trim().isNotEmpty ? "Olá, ${nomeContato.trim()}! " : "Olá! ";
    final msg = "${saudacao}Sou o técnico da Eletro Heinzen e estou a caminho para o atendimento da O.S. #$numOS.";
    final url = Uri.parse("https://wa.me/$numero?text=${Uri.encodeComponent(msg)}");
    try {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  void _abrirSeletorWhatsAppOS(OrdemServico os) {
    final cNome = os.cliente.trim().toLowerCase();
    DadosCliente? cli;
    if (cNome.isNotEmpty) {
      cli = _listaClientesCache.where((c) =>
          c.nome.trim().toLowerCase() == cNome ||
          cNome.contains(c.nome.trim().toLowerCase()) ||
          c.nome.trim().toLowerCase().contains(cNome)).firstOrNull;
    }

    final String fonePrincipal = os.telefone.trim().isNotEmpty ? os.telefone.trim() : (cli?.telefone ?? '').trim();
    final String nomeSindico = (cli?.responsavel ?? '').trim().isNotEmpty ? cli!.responsavel.trim() : 'Síndico / Cliente';

    final String foneZelador = (cli?.zeladorWhatsapp ?? '').trim();
    final String nomeZelador = (cli?.zelador ?? '').trim().isNotEmpty ? cli!.zelador.trim() : 'Zelador';

    final String foneAdm = (cli?.administradoraWhatsapp ?? '').trim();
    final String nomeAdm = (cli?.administradora ?? '').trim().isNotEmpty ? cli!.administradora.trim() : 'Administradora';

    final List<Map<String, String>> contatos = [];
    if (fonePrincipal.isNotEmpty) {
      contatos.add({'cargo': 'Síndico / Cliente', 'nome': nomeSindico, 'fone': fonePrincipal, 'icone': '👔'});
    }
    if (foneZelador.isNotEmpty && foneZelador != fonePrincipal) {
      contatos.add({'cargo': 'Zelador', 'nome': nomeZelador, 'fone': foneZelador, 'icone': '🔧'});
    }
    if (foneAdm.isNotEmpty && foneAdm != fonePrincipal && foneAdm != foneZelador) {
      contatos.add({'cargo': 'Administradora', 'nome': nomeAdm, 'fone': foneAdm, 'icone': '🏢'});
    }

    if (contatos.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Nenhum telefone cadastrado para esta O.S.')),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      backgroundColor: corCardFundo,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        side: BorderSide(color: corVerdeWhats, width: 1.5),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.chat_rounded, color: corVerdeWhats, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Chamar no WhatsApp • O.S. #${os.numeroOS}',
                      style: const TextStyle(color: corVerdeWhats, fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.grey, size: 20),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              Text('Condomínio / Cliente: ${os.cliente}', style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              const Text('ESCOLHA PARA QUEM DESEJA ENVIAR MENSAGEM:', style: TextStyle(color: corCianoSuave, fontSize: 10.5, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              ...contatos.map((c) => Container(
                margin: const EdgeInsets.only(bottom: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFF142030),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white12),
                ),
                child: ListTile(
                  dense: true,
                  leading: Text(c['icone'] ?? '📱', style: const TextStyle(fontSize: 20)),
                  title: Text('${c['cargo']}: ${c['nome']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12.5)),
                  subtitle: Text('WhatsApp: ${c['fone']}', style: const TextStyle(color: corVerdeWhats, fontSize: 11)),
                  trailing: const Icon(Icons.arrow_forward_ios_rounded, color: corVerdeWhats, size: 14),
                  onTap: () {
                    Navigator.pop(ctx);
                    _abrirWhatsAtendente(c['fone']!, os.numeroOS, nomeContato: c['nome']);
                  },
                ),
              )),
              if (contatos.length > 1) ...[
                const SizedBox(height: 6),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: corVerdeWhats,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    icon: const Icon(Icons.mark_chat_read_rounded, size: 16),
                    label: const Text('📢 Enviar para Todos (Síndico, Zelador e Adm)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                    onPressed: () async {
                      Navigator.pop(ctx);
                      for (final c in contatos) {
                        await _abrirWhatsAtendente(c['fone']!, os.numeroOS, nomeContato: c['nome']);
                        await Future.delayed(const Duration(milliseconds: 600));
                      }
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  void _modalDetalhesOSCompleta(OrdemServico os) {
    final sec = CicloOSHelper.parsearDescricao(os.descricaoProblema, ocultarValores: !_ehGestor);
    final frentes = CicloOSHelper.parsearFrentesParalelas(os.descricaoProblema, ocultarValores: !_ehGestor);
    final escopoRuaVisivel = frentes.temFrenteRua ? frentes.escopoRua : sec.etapaCorpo;
    final obsVisivel = (os.observacaoTecnico ?? '').trim().isNotEmpty
        ? (_ehGestor ? os.observacaoTecnico!.trim() : CicloOSHelper.ocultarValoresParaTecnico(os.observacaoTecnico!))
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
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: _corPrioridade(os.prioridade).withAlpha(40), borderRadius: BorderRadius.circular(6), border: Border.all(color: _corPrioridade(os.prioridade))),
                      child: Text("${os.numeroOS} • ${os.prioridade.toUpperCase()}", style: TextStyle(color: _corPrioridade(os.prioridade), fontWeight: FontWeight.bold, fontSize: 11)),
                    ),
                    Text(os.status.toUpperCase(), style: const TextStyle(color: corCianoEletrico, fontWeight: FontWeight.bold, fontSize: 11)),
                  ],
                ),
                const SizedBox(height: 10),
                Text(os.cliente, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: corTextoClaro)),
                Text("📄 CPF/CNPJ: ${_mapaDocClientes[os.cliente.trim().toLowerCase()] ?? 'Não informado'}", style: const TextStyle(fontSize: 11, color: Colors.grey)),
                if (os.telefone.isNotEmpty) Text("📞 Telefone: ${os.telefone}", style: const TextStyle(fontSize: 11.5, color: corCianoSuave)),
                const SizedBox(height: 8),
                if (os.endereco.isNotEmpty)
                  InkWell(
                    onTap: () => _abrirMapa(os.endereco),
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(color: corCianoEletrico.withOpacity(0.1), borderRadius: BorderRadius.circular(8), border: Border.all(color: corCianoEletrico.withOpacity(0.4))),
                      child: Row(
                        children: [
                          const Icon(Icons.navigation_rounded, color: corCianoEletrico, size: 16),
                          const SizedBox(width: 6),
                          Expanded(child: Text("📍 ${os.endereco}", style: const TextStyle(color: corCianoSuave, fontSize: 11.5, fontWeight: FontWeight.bold))),
                          const Text("ABRIR GPS", style: TextStyle(color: corCianoEletrico, fontSize: 10, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 10),
                const Text("Solicitação / Parecer:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: corTextoClaro)),
                const SizedBox(height: 4),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: const Color(0x33000000), borderRadius: BorderRadius.circular(8)),
                  child: Text(sec.solicitacaoInicial, style: const TextStyle(fontSize: 12.5, color: corTextoClaro)),
                ),
                if (sec.itensPecas.isNotEmpty && !frentes.temFrenteRua) ...[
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
                if (escopoRuaVisivel.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text("Escopo da Rua:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.amberAccent)),
                  const SizedBox(height: 4),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: Colors.amberAccent.withOpacity(0.1), borderRadius: BorderRadius.circular(8)),
                    child: Text(escopoRuaVisivel, style: const TextStyle(fontSize: 12.5, color: corTextoClaro)),
                  ),
                ],
                if (obsVisivel.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text("Relatório Técnico / Peças Aplicadas:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: corVerdeWhats)),
                  const SizedBox(height: 4),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: const Color(0x2625D366), borderRadius: BorderRadius.circular(8), border: Border.all(color: corVerdeWhats.withOpacity(0.5))),
                    child: Text(obsVisivel, style: const TextStyle(fontSize: 12, color: corVerdeWhats)),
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

  void _modalEnviarParaGerirCiclo(OrdemServico os) {
    final frentes = CicloOSHelper.parsearFrentesParalelas(os.descricaoProblema);
    final bool ehParaleloAtivo = frentes.temFrenteRua && frentes.ruaAtiva;

    final textoInicial = ehParaleloAtivo
        ? ''
        : (_ehGestor ? (os.observacaoTecnico ?? '') : CicloOSHelper.ocultarValoresParaTecnico(os.observacaoTecnico ?? ''));
    final relatorioC = TextEditingController(text: textoInicial);
    String situacao = 'Executado';
    bool enviando = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: corCianoEletrico),
          ),
          title: const Row(
            children: [
              Icon(Icons.alt_route_rounded, color: corCianoEletrico, size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Enviar para Gerir Ciclo de O.S.',
                  style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(os.cliente, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: corTextoClaro)),
                if (os.numeroOS.isNotEmpty) Text("Ref: ${os.numeroOS}", style: const TextStyle(fontSize: 11, color: Colors.grey)),
                const SizedBox(height: 10),
                const Text('SITUAÇÃO DO ATENDIMENTO:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('✅ Serviço Executado', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                      selected: situacao == 'Executado',
                      selectedColor: corVerdeWhats,
                      onSelected: (_) => setD(() => situacao = 'Executado'),
                    ),
                    ChoiceChip(
                      label: const Text('⚠️ Não Executado / Ocorrência', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                      selected: situacao == 'Ocorrencia',
                      selectedColor: Colors.orangeAccent,
                      onSelected: (_) => setD(() => situacao = 'Ocorrencia'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: relatorioC,
                  minLines: 4,
                  maxLines: 7,
                  decoration: InputDecoration(
                    labelText: situacao == 'Executado'
                        ? 'Laudo Técnico / Peças Aplicadas *'
                        : 'Motivo / Ocorrência na Rua *',
                    hintText: situacao == 'Executado'
                        ? 'Descreva o serviço executado, testes ou peças necessárias...'
                        : 'Ex: Cliente ausente, precisa recolher para bancada, falta de peça...',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: corCianoEletrico.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: corCianoEletrico.withOpacity(0.5)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.business_rounded, color: corCianoEletrico, size: 16),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          ehParaleloAtivo && frentes.bancadaAtiva
                              ? '⚡ Execução simultânea: o status irá para Executado Parcial enquanto a Bancada finaliza.'
                              : 'A O.S. será devolvida para Gerir Ciclo de O.S. (Torre de Controle) para definição da próxima etapa.',
                          style: const TextStyle(color: Colors.white70, fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: corCianoEletrico,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              ),
              icon: enviando
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2))
                  : const Icon(Icons.check_circle_rounded, size: 16),
              label: const Text('Enviar para Gerir Ciclo de O.S.', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
              onPressed: enviando
                  ? null
                  : () async {
                      final relatorio = relatorioC.text.trim();
                      if (relatorio.isEmpty) {
                        ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Preencha o laudo / motivo!')));
                        return;
                      }
                      setD(() => enviando = true);
                      try {
                        final prefixo = situacao == 'Executado'
                            ? "[RUA EXECUTADO - ${widget.usuarioLogado.nome}]"
                            : "[RUA OCORRÊNCIA - ${widget.usuarioLogado.nome}]";

                        bool ambasConcluidas = true;
                        // Atualiza estado visual no celular na hora (independente de sinal)
                        setState(() {
                          os.observacaoTecnico = "$prefixo: $relatorio";
                          if (ehParaleloAtivo) {
                            os.descricaoProblema = os.descricaoProblema.replaceFirst(RegExp(r'=== FRENTE RUA \[[A-Z]+\]'), '=== FRENTE RUA [CONCLUIDA]');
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
                            frente: 'RUA',
                            laudoFrente: "$prefixo: $relatorio",
                            equipamentos: os.equipamentos,
                          );
                        } else {
                          await ServicoOS.atualizarCicloOS(
                            id: os.id,
                            numeroOS: os.numeroOS,
                            novoStatus: CicloOSStatus.aguardandoEscritorio,
                            observacaoTecnico: "$prefixo: $relatorio",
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
                                    ? '✅ O.S. enviada para Gerir Ciclo de O.S.!'
                                    : '⏳ Parte da Rua concluída! Status: Executado Parcial (aguardando Bancada).',
                              ),
                            ),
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
        ),
      ),
    );
  }
  void _modalEditarRelatorioOS(OrdemServico os) {
    final textoInicial = _ehGestor
        ? (os.observacaoTecnico ?? '')
        : CicloOSHelper.ocultarValoresParaTecnico(os.observacaoTecnico ?? '');
    final relatorioC = TextEditingController(text: textoInicial);
    bool salvando = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corCianoEletrico)),
          title: const Row(
            children: [
              Icon(Icons.edit_note_rounded, color: corCianoEletrico, size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text('Editar / Complementar Peças', style: TextStyle(color: corCianoEletrico, fontSize: 15, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(os.cliente, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: corTextoClaro)),
                if (os.numeroOS.isNotEmpty) Text("Ref: ${os.numeroOS}", style: const TextStyle(fontSize: 11, color: Colors.grey)),
                const SizedBox(height: 10),
                TextField(
                  controller: relatorioC,
                  minLines: 4,
                  maxLines: 8,
                  decoration: const InputDecoration(
                    labelText: 'Relatório do Serviço / Peças Trocadas',
                    hintText: 'Adicione as peças aplicadas ou complemente o relatório...',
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
                      final novoRel = relatorioC.text.trim();
                      if (novoRel.isEmpty) return;
                      setD(() => salvando = true);

                      try {
                        await ServicoOS.atualizarCicloOS(
                          id: os.id,
                          numeroOS: os.numeroOS,
                          novoStatus: os.status,
                          observacaoTecnico: novoRel,
                        );
                      } catch (_) {}

                      if (ctx.mounted) Navigator.pop(ctx);
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(backgroundColor: Colors.green, content: Text('✅ Relatório atualizado!')),
                        );
                      }
                    },
              child: salvando
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2))
                  : const Text('Salvar Alterações'),
            ),
          ],
        ),
      ),
    );
  }

  void _modalAdicionarEquipamento(OrdemServico os) {
    final tipoC = TextEditingController();
    final marcaC = TextEditingController();
    final modeloC = TextEditingController();
    final potenciaC = TextEditingController();
    final tensaoC = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corCianoEletrico)),
        title: const Text('⚙️ Adicionar Equipamento', style: TextStyle(color: corCianoEletrico, fontSize: 16, fontWeight: FontWeight.bold)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: tipoC, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Tipo (Ex: Motobomba, Inversor, Sauna) *', isDense: true)),
              const SizedBox(height: 8),
              TextField(controller: marcaC, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Marca (Ex: Dancor, WEG, Jacuzzi)', isDense: true)),
              const SizedBox(height: 8),
              TextField(controller: modeloC, decoration: const InputDecoration(labelText: 'Modelo', isDense: true)),
              const SizedBox(height: 8),
              TextField(controller: potenciaC, decoration: const InputDecoration(labelText: 'Potência (Ex: 1.5 CV, 2.0 HP)', isDense: true)),
              const SizedBox(height: 8),
              TextField(controller: tensaoC, decoration: const InputDecoration(labelText: 'Tensão (Ex: 220V Bifásico, 380V)', isDense: true)),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black),
            child: const Text('Adicionar', style: TextStyle(fontWeight: FontWeight.bold)),
            onPressed: () async {
              final t = tipoC.text.trim();
              if (t.isEmpty) return;
              final novoEq = EquipamentoRelatorio(
                tipo: t,
                marca: marcaC.text.trim(),
                modelo: modeloC.text.trim(),
                potencia: potenciaC.text.trim(),
                tensao: tensaoC.text.trim(),
              );

              setState(() {
                os.equipamentos.add(novoEq);
              });

              await ServicoOS.atualizarCicloOS(
                id: os.id,
                numeroOS: os.numeroOS,
                novoStatus: os.status,
                equipamentos: os.equipamentos,
              );
              if (ctx.mounted) Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
  }

  void _confirmarAcaoComModal({
    required String titulo,
    required String mensagem,
    required Color corAcao,
    required VoidCallback onConfirmar,
  }) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: corAcao)),
        title: Text(titulo, style: TextStyle(color: corAcao, fontSize: 16, fontWeight: FontWeight.bold)),
        content: Text(mensagem, style: const TextStyle(color: corTextoClaro, fontSize: 13)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: corAcao, foregroundColor: Colors.white),
            onPressed: () {
              Navigator.pop(ctx);
              onConfirmar();
            },
            child: const Text('Confirmar'),
          ),
        ],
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

  void _verificarNovasOS(List<OrdemServico> lista) {
    if (_popupAberto || !mounted) return;

    final pendentesNaoVistas = lista.where((os) {
      final frentes = CicloOSHelper.parsearFrentesParalelas(os.descricaoProblema);
      final bool ehPend = frentes.temFrenteRua ? frentes.ruaPendente : (os.status == 'Pendente');
      return ehPend &&
          !os.visualizadoPeloTecnico &&
          !_idsNotificadosNestaSessao.contains(os.id ?? os.numeroOS);
    }).toList();

    if (pendentesNaoVistas.isNotEmpty) {
      final nova = pendentesNaoVistas.first;
      _popupAberto = true;
      _idsNotificadosNestaSessao.add(nova.id ?? nova.numeroOS);

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _exibirPopupNovaOS(nova);
      });
    }
  }

  void _exibirPopupNovaOS(OrdemServico os) {
    final sec = CicloOSHelper.parsearDescricao(os.descricaoProblema, ocultarValores: !_ehGestor);
    final frentes = CicloOSHelper.parsearFrentesParalelas(os.descricaoProblema, ocultarValores: !_ehGestor);
    final escopoVisivel = frentes.temFrenteRua ? frentes.escopoRua : sec.etapaCorpo;
    final textoServico = escopoVisivel.isNotEmpty
        ? "${sec.solicitacaoInicial}\n\n[RUA / CAMPO]\n$escopoVisivel"
        : sec.solicitacaoInicial;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: _corPrioridade(os.prioridade), width: 2),
        ),
        title: Row(
          children: [
            Icon(Icons.notification_important, color: _corPrioridade(os.prioridade), size: 24),
            const SizedBox(width: 8),
            const Expanded(
              child: Text('🚨 NOVA O.S. RECEBIDA!', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: _corPrioridade(os.prioridade).withAlpha(40), borderRadius: BorderRadius.circular(6)),
              child: Text("PRIORIDADE: ${os.prioridade.toUpperCase()} (${os.numeroOS})", style: TextStyle(color: _corPrioridade(os.prioridade), fontWeight: FontWeight.bold, fontSize: 11)),
            ),
            const SizedBox(height: 8),
            Text(os.cliente, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: corTextoClaro)),
            if (os.endereco.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text("📍 ${os.endereco}", style: const TextStyle(fontSize: 11.5, color: corCianoSuave, fontWeight: FontWeight.bold)),
              ),
            if (os.telefone.isNotEmpty) Text("📞 ${os.telefone}", style: const TextStyle(fontSize: 11, color: Colors.grey)),
            const SizedBox(height: 8),
            const Text("Serviço a executar:", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: Colors.grey)),
            const SizedBox(height: 4),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: const Color(0x33000000), borderRadius: BorderRadius.circular(6)),
              child: Text(textoServico, style: const TextStyle(fontSize: 12, color: corTextoClaro)),
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6)),
            child: const Text('Entendido / Ver O.S.'),
            onPressed: () {
              if (os.id != null) ServicoOS.marcarVisualizado(os.id);
              Navigator.pop(ctx);
            },
          ),
        ],
      ),
    ).then((_) => _popupAberto = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          BannerOSPrime(
            subtituloTela: 'Minhas Ordens de Serviço',
            exibirBotaoVoltar: true,
            acaoDireita: IconButton(
              tooltip: 'Meu Bloco de Notas',
              icon: const Icon(Icons.edit_note_rounded, color: corCianoEletrico, size: 24),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => TelaNotas(
                      usuarioKey: widget.usuarioLogado.usuario,
                      nomeUsuario: widget.usuarioLogado.nome,
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
            child: Row(
              children: [
                _botaoAbaOS('Ativas', '🟡 Rua', Colors.amberAccent),
                const SizedBox(width: 6),
                _botaoAbaOS('Aguardando', '🟠 No Ciclo', corCianoSuave),
                const SizedBox(width: 6),
                _botaoAbaOS('Concluidas', '🟢 Faturadas', corVerdeWhats),
              ],
            ),
          ),
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: _stream,
              builder: (context, snap) {
                List<OrdemServico> listaBase = [];

                if (snap.hasData && snap.data!.isNotEmpty) {
                  final todos = snap.data!.map((m) => OrdemServico.fromMap(m)).toList();
                  listaBase = _filtrarParaMeuUsuario(todos);
                  ServicoOS.salvarLocal(todos);
                } else {
                  listaBase = _listaOffline;
                }

                _verificarNovasOS(listaBase);

                final filtradas = listaBase.where((os) {
                  final st = os.status.trim().toLowerCase();
                  if (st == 'cancelada' || st.contains('exclu')) return false;
                  final frentes = CicloOSHelper.parsearFrentesParalelas(os.descricaoProblema);

                  if (_abaSelecionada == 'Ativas') {
                    return ((st == 'pendente' || st == 'em andamento') &&
                            !st.contains('bancada') &&
                            !st.contains('oficina') &&
                            !st.contains('escritório') &&
                            !st.contains('escritorio')) ||
                        frentes.ruaAtiva;
                  } else if (_abaSelecionada == 'Aguardando') {
                    return (frentes.ruaConcluida && st.contains('parcial')) ||
                        st.contains('escritório') ||
                        st.contains('escritorio') ||
                        st.contains('orçamento') ||
                        st.contains('orcamento') ||
                        st.contains('faturamento') ||
                        st == 'concluída' ||
                        st == 'concluida';
                  } else {
                    return st == 'faturada' || st == 'faturado';
                  }
                }).toList();

                if (filtradas.isEmpty) {
                  String msg = 'Nenhuma O.S. ativa de rua no momento.';
                  if (_abaSelecionada == 'Aguardando') msg = 'Nenhuma O.S. em Gerir Ciclo no momento.';
                  if (_abaSelecionada == 'Concluidas') msg = 'Nenhuma O.S. faturada ainda.';

                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(msg, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey, fontSize: 13)),
                    ),
                  );
                }

                return ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: filtradas.length,
                  itemBuilder: (_, i) {
                    final os = filtradas[i];
                    final stLower = os.status.trim().toLowerCase();
                    final sec = CicloOSHelper.parsearDescricao(os.descricaoProblema, ocultarValores: !_ehGestor);
                    final frentes = CicloOSHelper.parsearFrentesParalelas(os.descricaoProblema, ocultarValores: !_ehGestor);

                    final bool pendente = frentes.temFrenteRua ? frentes.ruaPendente : (stLower == 'pendente');
                    final bool emAndamento = frentes.temFrenteRua ? frentes.ruaAndamento : (stLower == 'em andamento');
                    final bool ehParcialConcluido = frentes.ruaConcluida && stLower.contains('parcial');
                    final bool aguardandoOrcamento = stLower.contains('orçamento') || stLower.contains('orcamento');
                    final bool noCicloEscritorio = ehParcialConcluido ||
                        stLower.contains('escritório') ||
                        stLower.contains('escritorio') ||
                        stLower.contains('faturamento') ||
                        stLower == 'concluída' ||
                        stLower == 'concluida';

                    final escopoRuaVisivel = frentes.temFrenteRua ? frentes.escopoRua : sec.etapaCorpo;
                    final String rawObs = (os.observacaoTecnico ?? '').trim();
                    final String obsFiltrada = CicloOSHelper.limparObservacaoTecnico(rawObs);
                    final obsVisivel = obsFiltrada.isNotEmpty
                        ? (_ehGestor ? obsFiltrada : CicloOSHelper.ocultarValoresParaTecnico(obsFiltrada))
                        : '';

                    String statusRotulo = os.status;
                    Color corStatus = corCianoSuave;
                    if (frentes.ruaAtiva && frentes.bancadaAtiva) {
                      statusRotulo = pendente ? '2 Frentes (Pendente)' : '2 Frentes (Em Campo)';
                      corStatus = Colors.purpleAccent;
                    } else if (ehParcialConcluido) {
                      statusRotulo = 'Parcial (Aguard. Bancada)';
                      corStatus = Colors.purpleAccent;
                    } else if (pendente) {
                      statusRotulo = 'Pendente';
                      corStatus = Colors.amberAccent;
                    } else if (emAndamento) {
                      statusRotulo = 'Em Andamento';
                      corStatus = corCianoEletrico;
                    } else if (aguardandoOrcamento) {
                      statusRotulo = 'Em Orçamento';
                      corStatus = Colors.orangeAccent;
                    } else if (noCicloEscritorio) {
                      statusRotulo = 'Em Gerir Ciclo';
                      corStatus = Colors.orangeAccent;
                    } else {
                      statusRotulo = 'Faturada';
                      corStatus = corVerdeWhats;
                    }

                    final atend = _extrairAtendente(os.descricaoProblema);
                    final foneAtend = _extrairFoneAtendente(os.descricaoProblema);

                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: pendente
                              ? _corPrioridade(os.prioridade).withAlpha(120)
                              : (emAndamento ? corCianoEletrico.withAlpha(90) : Colors.white12),
                          width: pendente ? 1.5 : 1,
                        ),
                      ),
                      child: InkWell(
                        onTap: () => _modalDetalhesOSCompleta(os),
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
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
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: corStatus.withOpacity(0.15),
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(color: corStatus.withOpacity(0.5)),
                                    ),
                                    child: Text(
                                      statusRotulo,
                                      style: TextStyle(color: corStatus, fontWeight: FontWeight.bold, fontSize: 10),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(os.cliente, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5, color: corTextoClaro)),
                              Padding(
                                padding: const EdgeInsets.only(top: 1, bottom: 2),
                                child: Text(
                                  "📄 CPF/CNPJ: ${_mapaDocClientes[os.cliente.trim().toLowerCase()] ?? 'Não informado'}",
                                  style: const TextStyle(fontSize: 11, color: corTextoClaro, fontWeight: FontWeight.bold),
                                ),
                              ),
                              if (atend != null)
                                Container(
                                  margin: const EdgeInsets.symmetric(vertical: 4),
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: Colors.amberAccent.withOpacity(0.12),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: Colors.amberAccent.withOpacity(0.6)),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.person_pin_circle_rounded, size: 16, color: Colors.amberAccent),
                                      const SizedBox(width: 5),
                                      Expanded(
                                        child: Text("Receber no Local: $atend", style: const TextStyle(fontSize: 11, color: Colors.amberAccent, fontWeight: FontWeight.bold)),
                                      ),
                                      if (foneAtend != null)
                                        ElevatedButton.icon(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: corVerdeWhats,
                                            foregroundColor: Colors.white,
                                            visualDensity: VisualDensity.compact,
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                          ),
                                          icon: const Icon(Icons.chat, size: 12),
                                          label: const Text('WhatsApp', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                          onPressed: () => _abrirSeletorWhatsAppOS(os),
                                        ),
                                    ],
                                  ),
                                ),
                              if (os.endereco.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2, bottom: 2),
                                  child: InkWell(
                                    onTap: () => _abrirMapa(os.endereco),
                                    borderRadius: BorderRadius.circular(6),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: corCianoEletrico.withOpacity(0.08),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: corCianoEletrico.withOpacity(0.3), width: 0.8),
                                      ),
                                      child: Row(
                                        children: [
                                          const Icon(Icons.navigation_rounded, size: 13, color: corCianoEletrico),
                                          const SizedBox(width: 5),
                                          Expanded(
                                            child: Text(
                                              "📍 ${os.endereco}",
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(fontSize: 11, color: corCianoSuave, fontWeight: FontWeight.bold),
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: corCianoEletrico,
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: const Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(Icons.directions_car_rounded, size: 11, color: Colors.black),
                                                SizedBox(width: 3),
                                                Text('GPS', style: TextStyle(color: Colors.black, fontSize: 9.5, fontWeight: FontWeight.bold)),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              if (os.telefone.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 2),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text("📞 ${os.telefone}", style: const TextStyle(fontSize: 11, color: corCianoSuave)),
                                      ),
                                      ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: corVerdeWhats,
                                          foregroundColor: Colors.white,
                                          visualDensity: VisualDensity.compact,
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                        ),
                                        icon: const Icon(Icons.chat, size: 13),
                                        label: const Text('WhatsApp', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                                        onPressed: () => _abrirSeletorWhatsAppOS(os),
                                      ),
                                    ],
                                  ),
                                ),
                              const SizedBox(height: 6),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(color: const Color(0x33000000), borderRadius: BorderRadius.circular(6)),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(sec.solicitacaoInicial, style: const TextStyle(fontSize: 12, color: corTextoClaro)),
                                    if (sec.itensPecas.isNotEmpty && !frentes.temFrenteRua) ...[
                                      const Divider(height: 10, color: Colors.white12),
                                      const Text("Peças / Serviços:", style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                                      Text(sec.itensPecas.map((e) => "• $e").join('\n'), style: const TextStyle(fontSize: 11.5, color: corTextoClaro)),
                                    ],
                                    if (escopoRuaVisivel.isNotEmpty) ...[
                                      const Divider(height: 10, color: Colors.white12),
                                      const Text("🚗 Escopo da Rua:", style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Colors.amberAccent)),
                                      Text(escopoRuaVisivel, style: const TextStyle(fontSize: 11.5, color: Colors.white70)),
                                    ],
                                  ],
                                ),
                              ),
                              if (obsVisivel.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(color: const Color(0x2625D366), borderRadius: BorderRadius.circular(6), border: Border.all(color: corVerdeWhats.withAlpha(90))),
                                  child: Text("Relatório Técnico: $obsVisivel", style: const TextStyle(fontSize: 11, color: corVerdeWhats)),
                                ),
                              ],
                              const SizedBox(height: 10),
                              if (_abaSelecionada == 'Ativas' && pendente)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: SizedBox(
                                    width: double.infinity,
                                    height: 38,
                                    child: ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
                                      icon: const Icon(Icons.play_arrow, size: 16),
                                      label: const Text('Iniciar Atendimento', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                                      onPressed: () => _confirmarAcaoComModal(
                                        titulo: 'Iniciar Atendimento?',
                                        mensagem: 'Deseja iniciar o atendimento da O.S. #${os.numeroOS} (${os.cliente}) agora?',
                                        corAcao: corCianoEletrico,
                                        onConfirmar: () async {
                                          // Muda o status na tela imediatamente (funciona mesmo sem internet)
                                          setState(() {
                                            if (frentes.temFrenteRua && frentes.ruaPendente) {
                                              os.descricaoProblema = os.descricaoProblema.replaceFirst('=== FRENTE RUA [PENDENTE]', '=== FRENTE RUA [ANDAMENTO]');
                                            } else {
                                              os.status = CicloOSStatus.emAndamentoRua;
                                            }
                                            os.visualizadoPeloTecnico = true;
                                          });

                                          if (frentes.temFrenteRua && frentes.ruaPendente) {
                                            await ServicoOS.iniciarRuaParalela(id: os.id, numeroOS: os.numeroOS);
                                          } else {
                                            await ServicoOS.atualizarCicloOS(
                                              id: os.id,
                                              numeroOS: os.numeroOS,
                                              novoStatus: CicloOSStatus.emAndamentoRua,
                                              visualizadoPeloTecnico: true,
                                            );
                                          }
                                        },
                                      ),
                                    ),
                                  ),
                                ),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text("Equipamentos vinculados (${os.equipamentos.length}):", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: corCianoEletrico)),
                                  if (pendente || emAndamento)
                                    ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: corCianoEletrico,
                                        foregroundColor: Colors.black,
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      ),
                                      icon: const Icon(Icons.add, size: 13),
                                      label: const Text('+ Equipamento', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                      onPressed: () => _modalAdicionarEquipamento(os),
                                    ),
                                ],
                              ),
                              if (os.equipamentos.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: os.equipamentos.map((eq) => Chip(
                                    backgroundColor: corCardFundo,
                                    side: const BorderSide(color: corCianoSuave, width: 0.8),
                                    label: Text("${eq.tipo} - ${eq.marca}", style: const TextStyle(fontSize: 10, color: corTextoClaro)),
                                    deleteIcon: (pendente || emAndamento) ? const Icon(Icons.close, size: 12, color: Colors.redAccent) : null,
                                    onDeleted: (pendente || emAndamento) ? () async {
                                      setState(() {
                                        os.equipamentos.remove(eq);
                                      });
                                      await ServicoOS.atualizarCicloOS(
                                        id: os.id,
                                        numeroOS: os.numeroOS,
                                        novoStatus: os.status,
                                        equipamentos: os.equipamentos,
                                      );
                                    } : null,
                                  )).toList(),
                                ),
                              ],
                              const SizedBox(height: 8),
                              if (_abaSelecionada == 'Ativas' && emAndamento)
                                SizedBox(
                                  width: double.infinity,
                                  height: 40,
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: Colors.orangeAccent,
                                      foregroundColor: Colors.black,
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                    ),
                                    icon: const Icon(Icons.alt_route_rounded, size: 16),
                                    label: const Text('Enviar para Gerir Ciclo de O.S.', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                    onPressed: () => _modalEnviarParaGerirCiclo(os),
                                  ),
                                ),
                              if ((noCicloEscritorio || aguardandoOrcamento) && stLower != 'faturada' && !ehParcialConcluido)
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      side: const BorderSide(color: corCianoEletrico),
                                      foregroundColor: corCianoEletrico,
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                    ),
                                    icon: const Icon(Icons.edit, size: 13),
                                    label: const Text('Editar / Adicionar Peças', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                                    onPressed: () => _modalEditarRelatorioOS(os),
                                  ),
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

  Widget _botaoAbaOS(String id, String rotulo, Color cor) {
    final sel = _abaSelecionada == id;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _abaSelecionada = id),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: sel ? cor.withOpacity(0.22) : corCardFundo,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: sel ? cor : Colors.white12, width: sel ? 1.4 : 1),
          ),
          child: Center(
            child: Text(
              rotulo,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: sel ? cor : Colors.grey,
                fontWeight: sel ? FontWeight.bold : FontWeight.normal,
                fontSize: 10.5,
              ),
            ),
          ),
        ),
      ),
    );
  }
}