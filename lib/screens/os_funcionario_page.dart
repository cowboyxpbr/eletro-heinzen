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
                    final obsVisivel = (os.observacaoTecnico ?? '').trim().isNotEmpty
                        ? (_ehGestor ? os.observacaoTecnico!.trim() : CicloOSHelper.ocultarValoresParaTecnico(os.observacaoTecnico!))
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
                                          onPressed: () => _abrirWhatsAtendente(foneAtend, os.numeroOS),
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
                              if (os.telefone.isNotEmpty) Text("📞 ${os.telefone}", style: const TextStyle(fontSize: 11, color: Colors.grey)),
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
                                        onConfirmar: () {
                                          if (frentes.temFrenteRua && frentes.ruaPendente) {
                                            ServicoOS.iniciarRuaParalela(id: os.id, numeroOS: os.numeroOS);
                                          } else {
                                            ServicoOS.atualizarCicloOS(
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