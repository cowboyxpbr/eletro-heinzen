import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';
import 'app_base.dart';

class TelaClientes extends StatefulWidget {
  const TelaClientes({super.key});
  @override
  State<TelaClientes> createState() => _TelaClientesState();
}

class _TelaClientesState extends State<TelaClientes> {
  String _filtro = '';
  List<DadosCliente> _lista = [];

  @override
  void initState() {
    super.initState();
    _carregarDados();
  }

  void _ordenarAlfabeticamente(List<DadosCliente> lista) {
    lista.sort((a, b) => a.nome.trim().toLowerCase().compareTo(b.nome.trim().toLowerCase()));
  }

  Future<void> _abrirWhatsCliente(String foneRaw, String nomeContato) async {
    final digitos = foneRaw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digitos.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Telefone não informado!')),
        );
      }
      return;
    }
    final foneFinal = digitos.startsWith('55') ? digitos : '55$digitos';
    final msg = Uri.encodeComponent('Olá $nomeContato, tudo bem? Aqui é da Eletro Heinzen.');
    final uri = Uri.parse('https://wa.me/$foneFinal?text=$msg');
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  Future<void> _carregarDados() async {
    final locais = await CacheOffline.carregarClientesLocal();
    _ordenarAlfabeticamente(locais);
    if (mounted) setState(() => _lista = locais);

    try {
      final res = await supabase.from('clientes').select().order('nome').timeout(const Duration(seconds: 4));
      final List<DadosCliente> remotos = [];
      if (res.isNotEmpty) {
        for (final m in (res as List)) {
          remotos.add(DadosCliente.fromMap(Map<String, dynamic>.from(m)));
        }
      }

      final Set<String> nomesNaNuvem = remotos.map((c) => c.nome.trim().toLowerCase()).toSet();
      for (final loc in locais) {
        if (loc.nome.trim().isNotEmpty && !nomesNaNuvem.contains(loc.nome.trim().toLowerCase())) {
          try {
            final payloadSubida = {
              'nome': loc.nome,
              'responsavel': loc.responsavel,
              'telefone': loc.telefone,
              'cpf_cnpj': loc.documento,
              'email': loc.email,
              'endereco': loc.endereco,
              'bairro': loc.bairro,
              'cidade': loc.cidade,
              'complemento': loc.complementoComExtras,
            };
            final ins = await supabase.from('clientes').insert(payloadSubida).select().maybeSingle().timeout(const Duration(seconds: 8));
            if (ins != null && ins['id'] != null) {
              loc.id = ins['id'].toString();
            }
            remotos.add(loc);
            nomesNaNuvem.add(loc.nome.trim().toLowerCase());
          } catch (_) {}
        }
      }

      final Map<String, DadosCliente> mapa = {};
      for (var c in remotos) {
        mapa[c.nome.trim().toLowerCase()] = c;
      }
      for (var c in locais) {
        mapa.putIfAbsent(c.nome.trim().toLowerCase(), () => c);
      }

      final unificada = mapa.values.toList();
      _ordenarAlfabeticamente(unificada);
      await CacheOffline.salvarClientesLocal(unificada);
      if (mounted) setState(() => _lista = unificada);
    } catch (_) {}
  }

  Widget _linhaDetalheLeitura(String rotulo, String valor, {Color corValor = corTextoClaro, Widget? acaoDireita}) {
    final textoExibir = valor.trim().isNotEmpty ? valor.trim() : 'Não informado';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFF0E1626),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0x2600D4FF)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(rotulo, style: const TextStyle(color: Colors.grey, fontSize: 10.5, fontWeight: FontWeight.bold)),
                const SizedBox(height: 3),
                SelectableText(
                  textoExibir,
                  style: TextStyle(
                    color: valor.trim().isNotEmpty ? corValor : Colors.white38,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (acaoDireita != null) acaoDireita,
        ],
      ),
    );
  }

  void _abrirModoLeituraCliente(DadosCliente c) {
    showDialog(
      context: context,
      builder: (ctxLeitura) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: corCianoEletrico, width: 1.4),
        ),
        titlePadding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
        contentPadding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        title: Row(
          children: [
            const CircleAvatar(
              radius: 18,
              backgroundColor: Color(0xFF0F354A),
              child: Icon(Icons.apartment, color: corCianoEletrico, size: 19),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('FICHA DO CLIENTE • MODO LEITURA', style: TextStyle(color: corCianoSuave, fontSize: 10, fontWeight: FontWeight.bold)),
                  Text(c.nome, style: const TextStyle(color: corTextoClaro, fontSize: 15, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close, color: Colors.grey, size: 20),
              tooltip: 'Fechar',
              onPressed: () => Navigator.pop(ctxLeitura),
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
                _linhaDetalheLeitura('📄 CPF / CNPJ', c.documento),
                _linhaDetalheLeitura(
                  '👔 Responsável / Síndico',
                  c.responsavel.trim().isNotEmpty
                      ? (c.telefone.trim().isNotEmpty ? '${c.responsavel} • ${c.telefone}' : c.responsavel)
                      : c.telefone,
                  corValor: corCianoSuave,
                  acaoDireita: c.telefone.trim().isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.chat, color: Colors.greenAccent, size: 20),
                          tooltip: 'Chamar Síndico no WhatsApp',
                          onPressed: () => _abrirWhatsCliente(c.telefone, c.responsavel.isNotEmpty ? c.responsavel : c.nome),
                        )
                      : null,
                ),
                _linhaDetalheLeitura(
                  '🔑 Zelador',
                  c.zelador.trim().isNotEmpty
                      ? (c.zeladorWhatsapp.trim().isNotEmpty ? '${c.zelador} • ${c.zeladorWhatsapp}' : c.zelador)
                      : c.zeladorWhatsapp,
                  corValor: Colors.amberAccent,
                  acaoDireita: c.zeladorWhatsapp.trim().isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.chat, color: Colors.greenAccent, size: 20),
                          tooltip: 'Chamar Zelador no WhatsApp',
                          onPressed: () => _abrirWhatsCliente(c.zeladorWhatsapp, c.zelador.isNotEmpty ? c.zelador : 'Zelador'),
                        )
                      : null,
                ),
                                _linhaDetalheLeitura(
                  '🏢 Administradora',
                  c.administradora.trim().isNotEmpty
                      ? (c.administradoraWhatsapp.trim().isNotEmpty ? '${c.administradora} • ${c.administradoraWhatsapp}' : c.administradora)
                      : c.administradoraWhatsapp,
                  corValor: Colors.lightBlueAccent,
                  acaoDireita: c.administradoraWhatsapp.trim().isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.chat, color: Colors.greenAccent, size: 20),
                          tooltip: 'Chamar Administradora no WhatsApp',
                          onPressed: () => _abrirWhatsCliente(c.administradoraWhatsapp, c.administradora.isNotEmpty ? c.administradora : 'Administradora'),
                        )
                      : null,
                ),
                _linhaDetalheLeitura('📧 E-mail da Administradora', c.administradoraEmail, corValor: Colors.lightBlueAccent),
                _linhaDetalheLeitura('📮 CEP', c.cep),
                _linhaDetalheLeitura('✉️ E-mail', c.email),
                _linhaDetalheLeitura('📍 Endereço Completo', c.enderecoCompleto),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: corCianoEletrico,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.edit, size: 17),
                        label: const Text('Editar Dados', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                        onPressed: () {
                          Navigator.pop(ctxLeitura);
                          _modalCliente(c);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          backgroundColor: const Color(0x1FFF5252),
                          foregroundColor: Colors.redAccent,
                          side: const BorderSide(color: Colors.redAccent, width: 1.2),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.delete_outline_rounded, size: 17),
                        label: const Text('Excluir Cliente', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                        onPressed: () {
                          Navigator.pop(ctxLeitura);
                          _excluirCliente(c);
                        },
                      ),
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

  void _modalCliente([DadosCliente? ed]) {
    final isEd = ed != null;
    final n = TextEditingController(text: ed?.nome ?? '');
    final r = TextEditingController(text: ed?.responsavel ?? '');
    final f = TextEditingController(text: ed?.telefone ?? '');
    final z = TextEditingController(text: ed?.zelador ?? '');
    final zw = TextEditingController(text: ed?.zeladorWhatsapp ?? '');
    final adm = TextEditingController(text: ed?.administradora ?? '');
    final admw = TextEditingController(text: ed?.administradoraWhatsapp ?? '');
    final adme = TextEditingController(text: ed?.administradoraEmail ?? '');
    final d = TextEditingController(text: ed?.documento ?? '');
    final m = TextEditingController(text: ed?.email ?? '');
    final e = TextEditingController(text: ed?.endereco ?? '');
    final b = TextEditingController(text: ed?.bairro ?? '');
    final c = TextEditingController(text: ed?.cidade ?? '');
    final cepC = TextEditingController(text: ed?.cep ?? '');
    final comp = TextEditingController(text: ed?.complementoLimpo ?? '');
    bool salvandoInterno = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corCianoEletrico)),
          title: Row(
            children: [
              Icon(isEd ? Icons.edit : Icons.person_add, color: corCianoEletrico, size: 20),
              const SizedBox(width: 8),
              Text(isEd ? 'Editar Cliente' : 'Novo Cliente', style: const TextStyle(color: corCianoEletrico, fontSize: 16, fontWeight: FontWeight.bold)),
            ],
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: n, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Nome do Cliente / Condomínio *', isDense: true)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: r, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Responsável / Síndico', isDense: true))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: f, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'WhatsApp Síndico', isDense: true))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: z, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Nome do Zelador', isDense: true))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: zw, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'WhatsApp do Zelador', isDense: true))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(controller: adm, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Administradora', isDense: true)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: admw, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'WhatsApp Administradora', isDense: true))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: adme, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'E-mail Administradora', isDense: true))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: d, decoration: const InputDecoration(labelText: 'CPF ou CNPJ', isDense: true))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: m, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'E-mail', isDense: true))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: cepC,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'CEP (Busca Auto)', isDense: true),
                          onChanged: (v) async {
                            final cLimpo = v.replaceAll(RegExp(r'[^0-9]'), '');
                            if (cLimpo.length == 8) {
                              try {
                                final rVia = await http.get(Uri.parse('https://viacep.com.br/ws/$cLimpo/json/')).timeout(const Duration(seconds: 4));
                                if (rVia.statusCode == 200) {
                                  final dVia = jsonDecode(rVia.body);
                                  if (dVia is Map && dVia['erro'] != true) {
                                    setM(() {
                                      if ((dVia['logradouro'] ?? '').toString().isNotEmpty && e.text.trim().isEmpty) e.text = dVia['logradouro'].toString();
                                      if ((dVia['bairro'] ?? '').toString().isNotEmpty) b.text = dVia['bairro'].toString();
                                      if ((dVia['localidade'] ?? '').toString().isNotEmpty) {
                                        final ufV = (dVia['uf'] ?? '').toString().trim();
                                        c.text = ufV.isNotEmpty ? '${dVia['localidade']} - $ufV' : dVia['localidade'].toString();
                                      }
                                    });
                                  }
                                }
                              } catch (_) {}
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 3,
                        child: TextField(controller: e, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Rua e Número', isDense: true)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: b, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Bairro', isDense: true))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: c, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Cidade', isDense: true))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(controller: comp, decoration: const InputDecoration(labelText: 'Complemento / Referência', isDense: true)),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: salvandoInterno ? null : () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8)),
              onPressed: salvandoInterno
                  ? null
                  : () async {
                      final nomeLimpo = n.text.trim();
                      if (nomeLimpo.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Informe o nome do cliente!')));
                        return;
                      }
                      setM(() => salvandoInterno = true);
                      final idFinal = ed?.id ?? DateTime.now().millisecondsSinceEpoch.toString();
                      final clienteAtualizado = DadosCliente(
                        id: idFinal,
                        nome: nomeLimpo,
                        responsavel: r.text.trim(),
                        telefone: f.text.trim(),
                        zelador: z.text.trim(),
                        zeladorWhatsapp: zw.text.trim(),
                        administradora: adm.text.trim(),
                        administradoraWhatsapp: admw.text.trim(),
                        administradoraEmail: adme.text.trim(),
                        documento: d.text.trim(),
                        email: m.text.trim(),
                        endereco: e.text.trim(),
                        bairro: b.text.trim(),
                        cidade: c.text.trim(),
                        cep: cepC.text.trim(),
                        complemento: comp.text.trim(),
                      );

                      final locais = await CacheOffline.carregarClientesLocal();
                      locais.removeWhere((item) => (item.id != null && item.id == idFinal) || item.nome.trim().toLowerCase() == nomeLimpo.toLowerCase());
                      locais.add(clienteAtualizado);
                      _ordenarAlfabeticamente(locais);
                      await CacheOffline.salvarClientesLocal(locais);
                      if (mounted) setState(() => _lista = List.from(locais));

                      try {
                        final Map<String, dynamic> payload = {
                          'nome': clienteAtualizado.nome,
                          'responsavel': clienteAtualizado.responsavel,
                          'telefone': clienteAtualizado.telefone,
                          'cpf_cnpj': clienteAtualizado.documento,
                          'email': clienteAtualizado.email,
                          'endereco': clienteAtualizado.endereco,
                          'bairro': clienteAtualizado.bairro,
                          'cidade': clienteAtualizado.cidade,
                          'complemento': clienteAtualizado.complementoComExtras,
                        };
                        if (isEd && ed.id != null) {
                          await supabase.from('clientes').update(payload).eq('id', ed.id!).timeout(const Duration(seconds: 4));
                        } else {
                          final res = await supabase.from('clientes').insert(payload).select().maybeSingle().timeout(const Duration(seconds: 4));
                          if (res != null && res['id'] != null) {
                            clienteAtualizado.id = res['id'].toString();
                            await CacheOffline.salvarClientesLocal(locais);
                          }
                        }
                      } catch (_) {}

                      if (ctx.mounted) Navigator.pop(ctx);
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.green, content: Text(isEd ? '✅ Cliente atualizado!' : '✅ Cliente cadastrado com sucesso!')));
                      }
                    },
              child: salvandoInterno
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2))
                  : Text(isEd ? 'Salvar Alterações' : 'Cadastrar'),
            ),
          ],
        ),
      ),
    );
  }

  void _excluirCliente(DadosCliente c) async {
    final conf = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Colors.redAccent)),
        title: const Row(
          children: [
            Icon(Icons.delete_forever_rounded, color: Colors.redAccent, size: 22),
            SizedBox(width: 8),
            Text('Excluir Cliente?', style: TextStyle(color: Colors.redAccent, fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: Text('Deseja realmente remover o cliente ${c.nome} do sistema?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            icon: const Icon(Icons.delete_outline_rounded, size: 16),
            onPressed: () => Navigator.pop(ctx, true),
            label: const Text('Sim, Excluir'),
          ),
        ],
      ),
    );

    if (conf == true) {
      final locais = await CacheOffline.carregarClientesLocal();
      locais.removeWhere((item) =>
          (c.id != null && item.id != null && item.id == c.id) ||
          item.nome.trim().toLowerCase() == c.nome.trim().toLowerCase() ||
          (c.documento.trim().isNotEmpty && item.documento.trim() == c.documento.trim()));
      _ordenarAlfabeticamente(locais);
      await CacheOffline.salvarClientesLocal(locais);
      if (mounted) setState(() => _lista = List.from(locais));

      bool excluiuRemoto = false;
      try {
        if (c.id != null) {
          final resId = await supabase.from('clientes').delete().eq('id', c.id!).select('id').timeout(const Duration(seconds: 5));
          excluiuRemoto = resId.isNotEmpty;
        }
        if (!excluiuRemoto && c.documento.trim().isNotEmpty) {
          final resDoc = await supabase.from('clientes').delete().eq('cpf_cnpj', c.documento.trim()).select('id').timeout(const Duration(seconds: 5));
          excluiuRemoto = resDoc.isNotEmpty;
        }
        if (!excluiuRemoto && c.nome.trim().isNotEmpty) {
          await supabase.from('clientes').delete().eq('nome', c.nome.trim()).timeout(const Duration(seconds: 5));
        }
      } catch (e) {
        debugPrint('Aviso exclusao cliente Supabase: $e');
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(backgroundColor: Colors.redAccent, content: Text('Cliente removido com sucesso!')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtrados = _lista.where((c) {
      if (_filtro.isEmpty) return true;
      final f = _filtro.toLowerCase();
      return c.nome.toLowerCase().contains(f) ||
          c.telefone.contains(f) ||
          c.responsavel.toLowerCase().contains(f) ||
          c.zelador.toLowerCase().contains(f) ||
          c.administradora.toLowerCase().contains(f);
    }).toList();
    _ordenarAlfabeticamente(filtrados);

    return Scaffold(
      body: Column(
        children: [
          const BannerOSPrime(subtituloTela: 'Cadastro de Clientes', exibirBotaoVoltar: true),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search, color: corCianoEletrico, size: 18),
                      hintText: 'Buscar por nome, síndico, zelador ou administradora...',
                      isDense: true,
                    ),
                    onChanged: (v) => setState(() => _filtro = v),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  visualDensity: VisualDensity.compact,
                  style: IconButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black),
                  icon: const Icon(Icons.person_add, size: 18),
                  tooltip: 'Adicionar Cliente',
                  onPressed: () => _modalCliente(),
                ),
              ],
            ),
          ),
          Expanded(
            child: filtrados.isEmpty
                ? const Center(child: Text('Nenhum cliente cadastrado.', style: TextStyle(color: Colors.grey, fontSize: 12)))
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    itemCount: filtrados.length,
                    itemBuilder: (_, i) {
                      final c = filtrados[i];
                      final resumoSecundario = [
                        if (c.responsavel.trim().isNotEmpty) '👔 ${c.responsavel.trim()}',
                        if (c.administradora.trim().isNotEmpty) '🏢 ${c.administradora.trim()}',
                        if (c.cidade.trim().isNotEmpty) '📍 ${c.cidade.trim()}',
                      ].join('  •  ');

                      return Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: const BorderSide(color: Color(0x3300D4FF)),
                        ),
                        child: ListTile(
                          dense: true,
                          onTap: () => _abrirModoLeituraCliente(c),
                          leading: const CircleAvatar(
                            radius: 16,
                            backgroundColor: Color(0xFF0F354A),
                            child: Icon(Icons.person, color: corCianoEletrico, size: 16),
                          ),
                          title: Text(
                            c.nome,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: corTextoClaro),
                          ),
                          subtitle: Text(
                            resumoSecundario.isNotEmpty ? resumoSecundario : 'Toque para abrir a ficha completa do cliente',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: corCianoSuave, fontSize: 11),
                          ),
                          trailing: const Icon(Icons.chevron_right, color: corCianoEletrico, size: 20),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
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
    if (widget.usuarioKey != null && widget.usuarioKey!.isNotEmpty) {
      final globais = await CacheOffline.carregarNotasLocal();
      globais.removeWhere((n) => n.id == idNota);
      globais.insert(0, NotaApp(id: idNota, titulo: tituloFinal, conteudo: c, dataHora: dataHoraFinal));
      await CacheOffline.salvarNotasLocal(globais);
    }

    if (_alarmeSelecionado != null) {
      await ServicoNotificacaoOneSignal.agendarAlarmeNotaPush(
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
