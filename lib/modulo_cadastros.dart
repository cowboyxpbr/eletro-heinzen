class TelaNotas extends StatefulWidget {
  final String? usuarioKey;
  final String? nomeUsuario;

  const TelaNotas({super.key, this.usuarioKey, this.nomeUsuario});

  @override
  State<TelaNotas> createState() => _TelaNotasState();
}

class _TelaNotasState extends State<TelaNotas> {
  List<NotaApp> _notas = [];

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final lista = await CacheOffline.carregarNotasLocal(usuarioKey: widget.usuarioKey);
    if (mounted) {
      setState(() => _notas = lista);
    }
  }

  void _abrirDetalheNota([NotaApp? notaExistente]) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TelaDetalheNota(
          nota: notaExistente,
          usuarioKey: widget.usuarioKey,
        ),
      ),
    );
    _carregar();
  }

  Future<void> _excluirNota(NotaApp n) async {
    final confirmou = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Colors.redAccent)),
        title: const Text('Excluir Anotação', style: TextStyle(color: Colors.redAccent, fontSize: 16)),
        content: Text('Deseja excluir "${n.titulo.isEmpty ? 'Sem Título' : n.titulo}"?', style: const TextStyle(color: corTextoClaro, fontSize: 13)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );

    if (confirmou == true) {
      final lista = await CacheOffline.carregarNotasLocal(usuarioKey: widget.usuarioKey);
      lista.removeWhere((item) => item.id == n.id);
      await CacheOffline.salvarNotasLocal(lista, usuarioKey: widget.usuarioKey);
      _carregar();
    }
  }

  @override
  Widget build(BuildContext context) {
    final subtitulo = (widget.nomeUsuario != null && widget.nomeUsuario!.trim().isNotEmpty)
        ? 'Notas de Campo • ${widget.nomeUsuario}'
        : 'Notas de Campo & Alarmes';

    return Scaffold(
      body: Column(
        children: [
          BannerOSPrime(subtituloTela: subtitulo, exibirBotaoVoltar: true),
          Expanded(
            child: _notas.isEmpty
                ? const Center(
                    child: Text(
                      'Nenhuma anotação ou alarme salvo.\nToque no botão "+" para criar!',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey, fontSize: 12),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: _notas.length,
                    itemBuilder: (_, i) {
                      final n = _notas[i];
                      final temAlarme = n.dataHora.contains('🔔 ALARME:');
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: BorderSide(color: temAlarme ? Colors.amberAccent.withOpacity(0.8) : Colors.white12, width: temAlarme ? 1.4 : 1),
                        ),
                        child: ListTile(
                          dense: true,
                          leading: CircleAvatar(
                            radius: 16,
                            backgroundColor: temAlarme ? Colors.amberAccent.withOpacity(0.2) : const Color(0xFF0F354A),
                            child: Icon(
                              temAlarme ? Icons.alarm_on_rounded : Icons.note_alt_rounded,
                              color: temAlarme ? Colors.amberAccent : corCianoEletrico,
                              size: 18,
                            ),
                          ),
                          title: Text(
                            n.titulo.isEmpty ? 'Sem Título' : n.titulo,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corTextoClaro),
                          ),
                          subtitle: Text(
                            n.dataHora,
                            style: TextStyle(
                              fontSize: 11,
                              color: temAlarme ? Colors.amberAccent : corCianoSuave,
                              fontWeight: temAlarme ? FontWeight.bold : FontWeight.normal,
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 18),
                                onPressed: () => _excluirNota(n),
                              ),
                              const Icon(Icons.arrow_forward_ios, size: 12, color: corCianoSuave),
                            ],
                          ),
                          onTap: () => _abrirDetalheNota(n),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.small(
        backgroundColor: corCianoEletrico,
        foregroundColor: Colors.black,
        child: const Icon(Icons.add, size: 20),
        onPressed: () => _abrirDetalheNota(),
      ),
    );
  }
}

class TelaDetalheNota extends StatefulWidget {
  final NotaApp? nota;
  final String? usuarioKey;

  const TelaDetalheNota({super.key, this.nota, this.usuarioKey});

  @override
  State<TelaDetalheNota> createState() => _TelaDetalheNotaState();
}

class _TelaDetalheNotaState extends State<TelaDetalheNota> {
  late final TextEditingController _titCtrl;
  late final TextEditingController _conteudoCtrl;
  late String dataCriacaoBase;
  DateTime? _alarmeSelecionado;

  @override
  void initState() {
    super.initState();
    _titCtrl = TextEditingController(text: widget.nota?.titulo ?? '');
    _conteudoCtrl = TextEditingController(text: widget.nota?.conteudo ?? '');
    final rawData = widget.nota?.dataHora ?? DateFormat('dd/MM/yyyy • HH:mm').format(DateTime.now());
    if (rawData.contains(' | 🔔 ALARME:')) {
      final partes = rawData.split(' | 🔔 ALARME:');
      dataCriacaoBase = partes.first.trim();
      try {
        _alarmeSelecionado = DateFormat('dd/MM/yyyy HH:mm').parse(partes.last.trim());
      } catch (_) {}
    } else {
      dataCriacaoBase = rawData;
    }
  }

  @override
  void dispose() {
    _titCtrl.dispose();
    _conteudoCtrl.dispose();
    super.dispose();
  }

  Future<void> _selecionarDataHoraAlarme() async {
    final agora = DateTime.now();
    final dataEscolhida = await showDatePicker(
      context: context,
      initialDate: _alarmeSelecionado ?? agora,
      firstDate: DateTime(agora.year, agora.month, agora.day),
      lastDate: DateTime(2035),
      builder: (ctx, child) => Theme(
        data: ThemeData.dark().copyWith(
          colorScheme: const ColorScheme.dark(
            primary: Colors.amberAccent,
            onPrimary: Colors.black,
            surface: corCardFundo,
          ),
        ),
        child: child!,
      ),
    );
    if (dataEscolhida == null || !mounted) return;

    final horaEscolhida = await showTimePicker(
      context: context,
      initialTime: _alarmeSelecionado != null
          ? TimeOfDay.fromDateTime(_alarmeSelecionado!)
          : TimeOfDay.fromDateTime(agora.add(const Duration(minutes: 5))),
      builder: (ctx, child) => Theme(
        data: ThemeData.dark().copyWith(
          colorScheme: const ColorScheme.dark(
            primary: Colors.amberAccent,
            onPrimary: Colors.black,
            surface: corCardFundo,
          ),
        ),
        child: child!,
      ),
    );
    if (horaEscolhida == null || !mounted) return;

    setState(() {
      _alarmeSelecionado = DateTime(
        dataEscolhida.year,
        dataEscolhida.month,
        dataEscolhida.day,
        horaEscolhida.hour,
        horaEscolhida.minute,
      );
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: Colors.amber.shade800,
        content: Text(
          '⏰ Alarme definido para ${DateFormat('dd/MM/yyyy às HH:mm').format(_alarmeSelecionado!)}! Toque no ✅ no topo para salvar.',
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  Future<void> _salvar() async {
    final t = _titCtrl.text.trim();
    final c = _conteudoCtrl.text.trim();
    if (t.isEmpty && c.isEmpty && _alarmeSelecionado == null) {
      Navigator.pop(context);
      return;
    }

    final String fmtAlarme = _alarmeSelecionado != null
        ? DateFormat('dd/MM/yyyy HH:mm').format(_alarmeSelecionado!)
        : '';
    final String dataHoraFinal = _alarmeSelecionado != null
        ? '$dataCriacaoBase | 🔔 ALARME: $fmtAlarme'
        : dataCriacaoBase;

    final lista = await CacheOffline.carregarNotasLocal(usuarioKey: widget.usuarioKey);
    final idNota = widget.nota?.id ?? DateTime.now().millisecondsSinceEpoch.toString();
    final tituloFinal = t.isEmpty ? 'Lembrete / Evento' : t;

    lista.removeWhere((n) => n.id == idNota);
    lista.insert(0, NotaApp(id: idNota, titulo: tituloFinal, conteudo: c, dataHora: dataHoraFinal));

    await CacheOffline.salvarNotasLocal(lista, usuarioKey: widget.usuarioKey);

    if (_alarmeSelecionado != null) {
      ServicoNotificacaoOneSignal.agendarAlarmeNotaPush(
        tituloNota: tituloFinal,
        conteudoNota: c,
        dataAlarmeLocal: _alarmeSelecionado!,
      );
    }

    if (mounted) Navigator.pop(context);
  }

  Future<void> _excluir() async {
    if (widget.nota == null) {
      Navigator.pop(context);
      return;
    }
    final lista = await CacheOffline.carregarNotasLocal(usuarioKey: widget.usuarioKey);
    lista.removeWhere((n) => n.id == widget.nota!.id);
    await CacheOffline.salvarNotasLocal(lista, usuarioKey: widget.usuarioKey);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final strAlarme = _alarmeSelecionado != null
        ? DateFormat('dd/MM/yyyy • HH:mm').format(_alarmeSelecionado!)
        : null;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: corCardFundo,
        title: const Text('Nota & Evento', style: TextStyle(color: corCianoEletrico, fontSize: 16)),
        actions: [
          IconButton(
            tooltip: 'Programar Alarme / Evento',
            icon: Icon(
              _alarmeSelecionado != null ? Icons.alarm_on_rounded : Icons.add_alarm_rounded,
              color: Colors.amberAccent,
            ),
            onPressed: _selecionarDataHoraAlarme,
          ),
          if (widget.nota != null)
            IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
              onPressed: _excluir,
            ),
          IconButton(
            icon: const Icon(Icons.check, color: corVerdeWhats),
            onPressed: _salvar,
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: _selecionarDataHoraAlarme,
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: _alarmeSelecionado != null ? const Color(0x26FFC107) : corCardFundo,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _alarmeSelecionado != null ? Colors.amberAccent : corCianoEletrico.withOpacity(0.5),
                    width: 1.2,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      _alarmeSelecionado != null ? Icons.notifications_active_rounded : Icons.event_available_rounded,
                      color: _alarmeSelecionado != null ? Colors.amberAccent : corCianoEletrico,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        strAlarme != null
                            ? '🔔 Alarme Programado: $strAlarme'
                            : '⏰ Toque aqui para programar Data e Hora de Alarme / Evento',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: _alarmeSelecionado != null ? Colors.amberAccent : corCianoSuave,
                        ),
                      ),
                    ),
                    if (_alarmeSelecionado != null)
                      InkWell(
                        onTap: () => setState(() => _alarmeSelecionado = null),
                        child: const Padding(
                          padding: EdgeInsets.all(4),
                          child: Icon(Icons.close, size: 16, color: Colors.redAccent),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _titCtrl,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: corTextoClaro),
              decoration: const InputDecoration(hintText: 'Título da nota ou evento...', border: InputBorder.none, filled: false),
            ),
            Text('Criada em: $dataCriacaoBase', style: const TextStyle(fontSize: 11, color: corCianoSuave)),
            const Divider(color: Colors.white24),
            Expanded(
              child: TextField(
                controller: _conteudoCtrl,
                maxLines: null,
                expands: true,
                style: const TextStyle(fontSize: 14, color: corTextoClaro),
                decoration: const InputDecoration(hintText: 'Digite suas anotações ou detalhes do evento...', border: InputBorder.none, filled: false),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
