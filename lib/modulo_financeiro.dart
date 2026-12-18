import 'package:http/http.dart' as http;
import 'dart:typed_data';
import 'servico_fiscal_bancario.dart';
import 'servico_arquivo.dart';
import 'package:flutter/foundation.dart';
import 'universal_io.dart';
import 'package:path_provider/path_provider.dart';
// ============================================================================
// ARQUIVO: FATURAMENTO, À VISTA (7D), BOLETO PARCELADO (30D) E ALERTA D+1
// lib/modulo_financeiro.dart
// ============================================================================

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'app_base.dart';
import 'models/os_model.dart';
import 'models/agenda_os_model.dart';
import 'services/servico_agenda_notificacoes.dart';
import 'modulo_documentos.dart';
import 'servico_licenca_bugs.dart';

export 'modulo_documentos.dart';
export 'modulo_cadastros.dart';

class ParcelaCobranca {
  int numero;
  double valor;
  String vencimento; // dd/MM/yyyy
  bool paga;
  String dataBaixa;
  String obsBaixa;
  String linhaDigitavel;
  String qrCodePix;
  String nossoNumero;
  String origemBoleto; // API_SICREDI | MANUAL_LEGADO | A_VISTA
  String seuNumero;
  String situacaoBancaria;
  String ultimaConsultaApi;
  String erroUltimaConsulta;
  List<String> alertasEmitidos;
  List<String> historicoEventos;

  ParcelaCobranca({
    required this.numero,
    required this.valor,
    required this.vencimento,
    this.paga = false,
    this.dataBaixa = '',
    this.obsBaixa = '',
    this.linhaDigitavel = '',
    this.qrCodePix = '',
    this.nossoNumero = '',
    this.origemBoleto = '',
    this.seuNumero = '',
    this.situacaoBancaria = '',
    this.ultimaConsultaApi = '',
    this.erroUltimaConsulta = '',
    List<String>? alertasEmitidos,
    List<String>? historicoEventos,
  })  : alertasEmitidos = alertasEmitidos != null ? List<String>.from(alertasEmitidos) : <String>[],
        historicoEventos = historicoEventos != null ? List<String>.from(historicoEventos) : <String>[];

  /// Classificacao individual boleto por boleto usando registros e identificadores (sem depender de data)
  bool get ehBoletoApi =>
      origemBoleto == 'API_SICREDI' ||
      nossoNumero.trim().isNotEmpty ||
      linhaDigitavel.trim().isNotEmpty;

  bool get ehAVista => origemBoleto == 'A_VISTA';

  bool get ehBoletoManualLegado => !ehBoletoApi && !ehAVista;

  String get rotuloOrigem => ehBoletoApi ? 'API Sicredi' : (ehAVista ? 'À Vista' : 'Manual Legado');

  String get identificadorExibicao => nossoNumero.trim().isNotEmpty
      ? 'Boleto NN ${nossoNumero.trim()}'
      : (seuNumero.trim().isNotEmpty ? 'Boleto ${seuNumero.trim()}' : 'Parcela $numero');

  void registrarEvento(String descricao) {
    final ts = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());
    final linha = '[$ts] $descricao';
    if (historicoEventos.isEmpty || historicoEventos.last != linha) {
      historicoEventos.add(linha);
      if (historicoEventos.length > 30) {
        historicoEventos.removeRange(0, historicoEventos.length - 30);
      }
    }
  }

  Map<String, dynamic> toMap() => {
        'numero': numero,
        'valor': valor,
        'vencimento': vencimento,
        'paga': paga,
        'data_baixa': dataBaixa,
        'obs_baixa': obsBaixa,
        'linha_digitavel': linhaDigitavel,
        'qr_code_pix': qrCodePix,
        'nosso_numero': nossoNumero,
        'origem_boleto': ehBoletoApi ? 'API_SICREDI' : (ehAVista ? 'A_VISTA' : 'MANUAL_LEGADO'),
        if (seuNumero.trim().isNotEmpty) 'seu_numero': seuNumero.trim(),
        if (situacaoBancaria.trim().isNotEmpty) 'situacao_bancaria': situacaoBancaria.trim(),
        if (ultimaConsultaApi.trim().isNotEmpty) 'ultima_consulta_api': ultimaConsultaApi.trim(),
        if (erroUltimaConsulta.trim().isNotEmpty) 'erro_ultima_consulta': erroUltimaConsulta.trim(),
        if (alertasEmitidos.isNotEmpty) 'alertas_emitidos': alertasEmitidos,
        if (historicoEventos.isNotEmpty) 'historico_eventos': historicoEventos,
      };

  factory ParcelaCobranca.fromMap(Map<String, dynamic> m) {
    final nn = (m['nosso_numero'] ?? '').toString().trim();
    final ld = (m['linha_digitavel'] ?? '').toString().trim();
    String orig = (m['origem_boleto'] ?? '').toString().trim();
    if (orig.isEmpty) {
      orig = (nn.isNotEmpty || ld.isNotEmpty) ? 'API_SICREDI' : 'MANUAL_LEGADO';
    }
    final rawAl = m['alertas_emitidos'];
    final rawHist = m['historico_eventos'];
    return ParcelaCobranca(
      numero: (m['numero'] is num) ? (m['numero'] as num).toInt() : 1,
      valor: (m['valor'] is num) ? (m['valor'] as num).toDouble() : 0.0,
      vencimento: (m['vencimento'] ?? '').toString(),
      paga: m['paga'] == true,
      dataBaixa: (m['data_baixa'] ?? '').toString(),
      obsBaixa: (m['obs_baixa'] ?? '').toString(),
      linhaDigitavel: ld,
      qrCodePix: (m['qr_code_pix'] ?? '').toString(),
      nossoNumero: nn,
      origemBoleto: orig,
      seuNumero: (m['seu_numero'] ?? '').toString(),
      situacaoBancaria: (m['situacao_bancaria'] ?? '').toString(),
      ultimaConsultaApi: (m['ultima_consulta_api'] ?? '').toString(),
      erroUltimaConsulta: (m['erro_ultima_consulta'] ?? '').toString(),
      alertasEmitidos: rawAl is List ? rawAl.map((e) => e.toString()).toList() : <String>[],
      historicoEventos: rawHist is List ? rawHist.map((e) => e.toString()).toList() : <String>[],
    );
  }
}
class PlanoCobranca {
  String tipoDoc; // Recibo | Nota Fiscal
  String numeroNota;
  String formaPagamento; // À Vista | Boleto Parcelado
  double valorTotal;
  double valorEntrada;
  String cpfCnpj;
  String emailCliente;
  String notaIdApi;
  String notaPdfUrl;
  String notaXmlUrl;
  List<ParcelaCobranca> parcelas;

  PlanoCobranca({
    required this.tipoDoc,
    this.numeroNota = '',
    required this.formaPagamento,
    required this.valorTotal,
    this.valorEntrada = 0.0,
    this.cpfCnpj = '',
    this.emailCliente = '',
    this.notaIdApi = '',
    this.notaPdfUrl = '',
    this.notaXmlUrl = '',
    required this.parcelas,
  });

  int get totalParcelas => parcelas.length;
  int get pagasCount => parcelas.where((p) => p.paga).length;
  bool get todasPagas => parcelas.isNotEmpty && parcelas.every((p) => p.paga);
  double get saldoRestante => parcelas.where((p) => !p.paga).fold(0.0, (acc, p) => acc + p.valor);

  Map<String, dynamic> toMap() => {
        'tipo_doc': tipoDoc,
        'numero_nota': numeroNota,
        'forma_pagamento': formaPagamento,
        'valor_total': valorTotal,
        'valor_entrada': valorEntrada,
        'cpf_cnpj': cpfCnpj,
        'email_cliente': emailCliente,
        'nota_id_api': notaIdApi,
        'nota_pdf_url': notaPdfUrl,
        'nota_xml_url': notaXmlUrl,
        'parcelas': parcelas.map((p) => p.toMap()).toList(),
      };

  factory PlanoCobranca.fromMap(Map<String, dynamic> m) => PlanoCobranca(
        tipoDoc: (m['tipo_doc'] ?? 'Recibo').toString(),
        numeroNota: (m['numero_nota'] ?? '').toString(),
        formaPagamento: (m['forma_pagamento'] ?? 'À Vista').toString(),
        valorTotal: (m['valor_total'] is num) ? (m['valor_total'] as num).toDouble() : 0.0,
        valorEntrada: (m['valor_entrada'] is num) ? (m['valor_entrada'] as num).toDouble() : 0.0,
        cpfCnpj: (m['cpf_cnpj'] ?? '').toString(),
        emailCliente: (m['email_cliente'] ?? '').toString(),
        notaIdApi: (m['nota_id_api'] ?? '').toString(),
        notaPdfUrl: (m['nota_pdf_url'] ?? '').toString(),
        notaXmlUrl: (m['nota_xml_url'] ?? '').toString(),
        parcelas: (m['parcelas'] is List)
            ? (m['parcelas'] as List).map((e) => ParcelaCobranca.fromMap(Map<String, dynamic>.from(e))).toList()
            : [],
      );
}

class CobrancaHelper {
  static final RegExp _regFin = RegExp(r'\[FIN_JSON\](.*?)\[/FIN_JSON\]', dotAll: true);
  static final RegExp _regOrcCloud = RegExp(r'\[ORC_CLOUD\](.*?)\[/ORC_CLOUD\]', dotAll: true);

  static String descricaoLimpa(String descricao) {
    return descricao
        .replaceAll(_regFin, '')
        .replaceAll(_regOrcCloud, '')
        .replaceAll(RegExp(r'\[(?:ORÇAMENTO APROVADO|ORCAMENTO APROVADO|ORÇAMENTO SALVO|ORCAMENTO SALVO|ORÇAMENTO DIRETO APROVADO)[^\]]*\][:\s-]*(?:Pronto para despacho na Torre de Controle\.?)?', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[(?:Obs\.?\s*Torre|TORRE|ADMIN|DEVOLVIDO|MOTIVO|RETORNO|PENDÊNCIA|AGUARDANDO|MSG|MENSAGEM)[^\]]*\][:\s-]*', caseSensitive: false), '')
        .trim();
  }

  static PlanoCobranca? extrairPlano(String descricao) {
    final m = _regFin.firstMatch(descricao);
    if (m == null) return null;
    try {
      final raw = jsonDecode(m.group(1)!.trim());
      if (raw is Map) {
        return PlanoCobranca.fromMap(Map<String, dynamic>.from(raw));
      }
    } catch (_) {}
    return null;
  }

  static String injetarPlano(String descricaoAtual, PlanoCobranca plano) {
    final limpa = descricaoLimpa(descricaoAtual);
    final jsonStr = jsonEncode(plano.toMap());
    return "$limpa\n[FIN_JSON]$jsonStr[/FIN_JSON]".trim();
  }

  static int diasAtraso(ParcelaCobranca p) {
    if (p.paga) return 0;
    try {
      final dt = DateFormat('dd/MM/yyyy').parseStrict(p.vencimento.trim());
      final agora = DateTime.now();
      final hoje = DateTime(agora.year, agora.month, agora.day);
      final venc = DateTime(dt.year, dt.month, dt.day);
      return hoje.difference(venc).inDays;
    } catch (_) {
      return 0;
    }
  }

  static bool isVencidaD1(ParcelaCobranca p) => !p.paga && diasAtraso(p) >= 1;

  static int diasParaVencimento(ParcelaCobranca p) {
    if (p.paga) return 9999;
    return -diasAtraso(p);
  }

  static bool isProximaVencimento(ParcelaCobranca p, {int janelaDias = 3}) {
    if (p.paga) return false;
    final d = diasParaVencimento(p);
    return d >= 0 && d <= janelaDias;
  }

  static List<ParcelaCobranca> gerarParcelas({
    required double valorAParcelar,
    required int qtdParcelas,
    required DateTime primeiroVencimento,
    required int intervaloDias,
  }) {
    final int qtd = qtdParcelas < 1 ? 1 : qtdParcelas;
    final int intervalo = intervaloDias < 1 ? 1 : (intervaloDias > 90 ? 90 : intervaloDias);
    final fmt = DateFormat('dd/MM/yyyy');

    final double baseCentavos = ((valorAParcelar * 100) / qtd).floorToDouble() / 100.0;
    final List<ParcelaCobranca> lista = [];
    double acumulado = 0.0;

    for (int i = 1; i <= qtd; i++) {
      double valorParcela;
      if (i == qtd) {
        valorParcela = double.parse((valorAParcelar - acumulado).toStringAsFixed(2));
      } else {
        valorParcela = baseCentavos;
        acumulado += baseCentavos;
      }
      final venc = primeiroVencimento.add(Duration(days: intervalo * (i - 1)));
      lista.add(ParcelaCobranca(
        numero: i,
        valor: valorParcela,
        vencimento: fmt.format(venc),
      ));
    }
    return lista;
  }

  static String sanitizarNomeArquivo(String texto) {
    const comAcento = 'áàâãäéèêëíìîïóòôõöúùûüçñÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇÑ';
    const semAcento = 'aaaaaeeeeiiiiooooouuuucnAAAAAEEEEIIIIOOOOOUUUUCN';
    String s = texto.trim();
    for (int i = 0; i < comAcento.length; i++) {
      s = s.replaceAll(comAcento[i], semAcento[i]);
    }
    s = s.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_').replaceAll(RegExp(r'_+'), '_');
    s = s.replaceAll(RegExp(r'^_|_$'), '');
    return s.isEmpty ? 'Cliente' : s;
  }

  static String montarNomeArquivoAutomatico({
    required String prefixo,
    required String clienteNome,
    String? numeroNota,
    String? numeroOS,
    ParcelaCobranca? parcela,
    int? totalParcelas,
  }) {
    final cli = sanitizarNomeArquivo(clienteNome);
    final nf = (numeroNota != null && numeroNota.trim().isNotEmpty) ? '_NF_${sanitizarNomeArquivo(numeroNota)}' : '';
    final os = (numeroOS != null && numeroOS.trim().isNotEmpty) ? '_${sanitizarNomeArquivo(numeroOS)}' : '';
    final parc = (parcela != null && totalParcelas != null)
        ? '_Parc_${parcela.numero}de${totalParcelas}_Venc_${parcela.vencimento.replaceAll('/', '-')}'
        : '';
    return '${prefixo}_${cli}${nf}${os}${parc}.pdf';
  }

  static String montarDiscriminacaoFiscalNFSe({
    required Map<String, dynamic> servico,
    required double valorTotal,
    required String formaPagamento,
    required bool recebidoNaHora,
    required String vencAVistaStr,
    required double valorEntrada,
    required List<ParcelaCobranca> parcelas,
  }) {
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    String descBruta = descricaoLimpa((servico['descricao'] ?? '').toString());

    // Extrai numero da O.S. (do campo numero_os ou da tag [OS #...])
    String numOS = (servico['numero_os'] ?? '').toString().trim();
    final matchOS = RegExp(r'\[?OS\s*#?\s*(?:OS-?)?(\d+)\]?', caseSensitive: false).firstMatch(descBruta);
    if (numOS.isEmpty && matchOS != null) {
      numOS = matchOS.group(1) ?? '';
    }

    // 1. Remove blocos completos de mensagens internas da Torre, Devolucao, Retorno, Pendencia e Observacoes de circulacao
    descBruta = descBruta
        .replaceAll(RegExp(r'\[(?:Obs\.?\s*Torre|TORRE|ADMIN|DEVOLVIDO|MOTIVO|RETORNO|PEND[EÊ]NCIA|AGUARDANDO|OBSERVA[CÇ][AÃ]O|MSG|MENSAGEM)[^\]]*\][:\s-]*', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[?OS\s*#?\s*(?:OS-?)?\d+\]?\s*[-:]?\s*', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[(?:RUA EXECUTADO|OFICINA|BANCADA|EXECU[CÇ][AÃ]O|EXECUTADO|OR[CÇ]AMENTO|SOLICITADO|SERVI[CÇ]O|T[EÉ]CNICO|LAUDO)[^\]]*\]:?\s*', caseSensitive: false), ' | ');

    // 2. Quebra os itens por "|", ";" ou quebra de linha
    final partesBrutas = descBruta.split(RegExp(r'[\|\n;]+'));
    final List<String> itensLimpos = [];

    for (final parte in partesBrutas) {
      String item = parte.trim();
      if (item.isEmpty) continue;

      // Ignora frases que sejam apenas avisos internos de torre/tecnico
      if (RegExp(r'^(?:obs\.?\s*torre|mensagem\s*da\s*torre|motivo\s*da?\s*devolu|devolvido\s*pela\s*torre|obs\.?\s*interna|aguardando\s*autoriza)', caseSensitive: false).hasMatch(item)) {
        continue;
      }

      // Remove valores individuais do item: ex. "(R$ 150,00)", "- R$ 150,00", "2x R$ 80,00 = R$ 160,00", "R$ 200,00"
      item = item
          .replaceAll(RegExp(r'\(\s*(?:\d+\s*[xX]\s*)?R\$\s*[\d.,]+(?:\s*=\s*R\$\s*[\d.,]+)?\s*\)', caseSensitive: false), '')
          .replaceAll(RegExp(r'[-–—:=]?\s*(?:\d+\s*[xX]\s*)?R\$\s*[\d.,]+', caseSensitive: false), '')
          .replaceAll(RegExp(r'^\d+\s*[-.)]\s*'), '')
          .replaceAll(RegExp(r'\s{2,}'), ' ')
          .replaceAll(RegExp(r'^[-:.,\s]+|[-:,\s]+$'), '')
          .trim();

      if (item.isNotEmpty) {
        itensLimpos.add(item);
      }
    }

    final sb = StringBuffer();
    if (numOS.isNotEmpty) {
      sb.writeln('REFERENTE A O.S. Nº $numOS');
    }
    sb.writeln('SERVICOS EXECUTADOS:');
    if (itensLimpos.isEmpty) {
      sb.writeln('1 - Prestacao de servicos eletricos e manutencao');
    } else {
      for (int i = 0; i < itensLimpos.length; i++) {
        sb.writeln('${i + 1} - ${itensLimpos[i]}');
      }
    }
    sb.writeln('VALOR TOTAL DA NOTA / O.S.: ${moeda.format(valorTotal)}');

    return sb.toString().trim();
  }
}

class TelaFaturamento extends StatefulWidget {
  final UsuarioApp? usuarioLogado;
  const TelaFaturamento({super.key, this.usuarioLogado});
  @override
  State<TelaFaturamento> createState() => _TelaFaturamentoState();
}

class _TelaFaturamentoState extends State<TelaFaturamento> {
  UsuarioApp? _usuarioAtual;
  bool get podeVerValores => _usuarioAtual == null || _usuarioAtual!.temAcessoValores;
  bool get podeEmitirNfBoleto => _usuarioAtual == null || _usuarioAtual!.temAcessoNfBoleto;

  late final Stream<List<Map<String, dynamic>>> _streamServicos;
  late final Stream<List<Map<String, dynamic>>> _streamOS;
  List<Map<String, dynamic>> _offline = [];
  List<Map<String, dynamic>> _orcamentosLocais = [];
  List<DadosCliente> _clientesCadastrados = [];
  String _aba = 'Pendente'; // Pendente | Receber | Faturado
  String _filtroPesquisa = '';
  bool _somenteVencidasD1 = false;
  bool _alertaD1JaMostrado = false;
  final Set<dynamic> _processadosLimpeza = {};
  bool _gerandoRelatorio = false;

  @override
  void initState() {
    super.initState();
    _usuarioAtual = widget.usuarioLogado;
    Future.microtask(() async {
      final baseUser = _usuarioAtual ?? await CacheOffline.obterSessaoAtiva();
      if (baseUser != null) {
        if (mounted) setState(() => _usuarioAtual = baseUser);
        try {
          final login = baseUser.usuario.trim().toLowerCase().replaceAll('@', '');
          final row = await supabase.from('usuarios').select().ilike('usuario', login).maybeSingle().timeout(const Duration(seconds: 5));
          if (row != null) {
            final atualizado = UsuarioApp.fromMap(row);
            await CacheOffline.salvarSessao(atualizado, true);
            if (mounted) setState(() => _usuarioAtual = atualizado);
          }
        } catch (_) {}
      }
    });
    _streamServicos = ServicoLicencaBugs.streamTabelaSegura('servicos', orderBy: 'id', ascending: false);
    _streamOS = ServicoLicencaBugs.streamTabelaSegura('ordens_servico', orderBy: 'id', ascending: false);
    _carregarOfflineEOrcamentos();
  }

  Future<void> _carregarOfflineEOrcamentos() async {
    final f = await CacheOffline.obterFilaServicosOffline();
    final orcs = await ServicoOrcamentosSalvos.carregar();
    final clis = await ServicoClientes.carregarClientes();
    if (mounted) {
      setState(() {
        _offline = f;
        _orcamentosLocais = orcs;
        _clientesCadastrados = clis;
      });
    }
  }

  DadosCliente? _buscarClienteDoServico(Map<String, dynamic> s) {
    final nomeCli = (s['cliente'] ?? '').toString().trim().toLowerCase();
    final docServico = (s['cpf_cnpj'] ?? '').toString().replaceAll(RegExp(r'\D'), '').trim();

    // 1. Busca por documento (CNPJ/CPF)
    if (docServico.isNotEmpty) {
      final porDoc = _clientesCadastrados.where((c) => c.documento.replaceAll(RegExp(r'\D'), '').trim() == docServico).firstOrNull;
      if (porDoc != null) return porDoc;
    }

    if (nomeCli.isEmpty) return null;

    // 2. Busca exata por nome
    final exato = _clientesCadastrados.where((c) => c.nome.trim().toLowerCase() == nomeCli).firstOrNull;
    if (exato != null) return exato;

    // 3. Busca por inclusao direta
    final porContem = _clientesCadastrados.where((c) {
      final nc = c.nome.trim().toLowerCase();
      return nc.isNotEmpty && (nc.contains(nomeCli) || nomeCli.contains(nc));
    }).firstOrNull;
    if (porContem != null) return porContem;

    // 4. Busca por palavras-chave ignorando prefixos comuns (cond, condominio, ed, edificio)
    final palavrasCli = nomeCli.replaceAll(RegExp(r'\b(cond|condominio|condomínio|ed|edi|edificio|edifício|residencial)\b'), '').split(RegExp(r'\s+')).where((p) => p.length >= 3).toList();
    if (palavrasCli.isNotEmpty) {
      return _clientesCadastrados.where((c) {
        final nc = c.nome.trim().toLowerCase();
        return palavrasCli.any((p) => nc.contains(p));
      }).firstOrNull;
    }

    return null;
  }

  String _obterCpfCnpjServico(Map<String, dynamic> s, PlanoCobranca? plano) {
    if (plano != null && plano.cpfCnpj.trim().isNotEmpty) return plano.cpfCnpj.trim();
    final direto = (s['cpf_cnpj'] ?? s['documento'] ?? '').toString().trim();
    if (direto.isNotEmpty) return direto;
    final cli = _buscarClienteDoServico(s);
    if (cli != null && cli.documento.trim().isNotEmpty) return cli.documento.trim();
    return '';
  }

  String _extrairNumeroOS(Map<String, dynamic> s) {
    final direto = (s['numero_os'] ?? '').toString().trim();
    if (direto.isNotEmpty) return direto;
    final desc = CobrancaHelper.descricaoLimpa((s['descricao'] ?? '').toString());
    final regex = RegExp(r'\[(?:OS\s*#?|O\.S\.?\s*#?)?(OS-[^\]]+|\d+[^\]]*)\]', caseSensitive: false);
    final match = regex.firstMatch(desc);
    if (match != null) return match.group(1)!.trim();
    return '';
  }

  void _limparAntigos(List<Map<String, dynamic>> lista) {
    final hoje = DateTime.now();
    final fmt = DateFormat('dd/MM/yyyy');
    for (var s in lista) {
      final id = s['id'];
      final st = (s['status'] ?? '').toString();
      // Nunca expurga registros que ainda estao em A Receber
      if (st.startsWith('A Receber')) continue;
      if (id != null &&
          !id.toString().startsWith('os_') &&
          !_processadosLimpeza.contains(id) &&
          (st == 'Faturado' || st == 'Quitado' || st.startsWith('Faturado')) &&
          s['data'] != null) {
        _processadosLimpeza.add(id);
        try {
          if (hoje.difference(fmt.parse(s['data'].toString())).inDays >= 20) {
            supabase.from('servicos').delete().eq('id', id).then((_) {});
          }
        } catch (_) {}
      }
    }
  }

  Future<void> _abrirWhatsAppCobranca({
    required String telefone,
    required String cliente,
    required String numeroNota,
    required String tipoDoc,
    required ParcelaCobranca parcela,
    required int totalParcelas,
  }) async {
    final limpo = telefone.replaceAll(RegExp(r'[^\d]'), '');
    if (limpo.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Cliente sem telefone cadastrado!')),
      );
      return;
    }
    final numZap = limpo.startsWith('55') ? limpo : '55$limpo';
    final docInfo = numeroNota.isNotEmpty ? "$tipoDoc Nº $numeroNota" : tipoDoc;
    final atraso = CobrancaHelper.diasAtraso(parcela);
    final statusTxt = atraso >= 1 ? "vencida em ${parcela.vencimento}" : "com vencimento em ${parcela.vencimento}";
    final boletoTxt = parcela.linhaDigitavel.trim().isNotEmpty ? "\n\n🏦 *Linha Digitável do Boleto (Sicredi) / Pix:*\n${parcela.linhaDigitavel.trim()}" : "";
    final msg = "Olá $cliente! Passando para lembrar da parcela ${parcela.numero}/$totalParcelas ($docInfo) no valor de R\$ ${parcela.valor.toStringAsFixed(2)}, $statusTxt.$boletoTxt\n\nQualquer dúvida estamos à disposição!";
    final url = Uri.parse("https://wa.me/$numZap?text=${Uri.encodeComponent(msg)}");
    try {
      if (await canLaunchUrl(url)) {
        await launchUrl(url, mode: LaunchMode.externalApplication);
      } else {
        await launchUrl(url);
      }
    } catch (_) {}
  }

  Future<void> _abrirCentralEnvioDownloadNFSe({
    required Map<String, dynamic> servico,
    required String numeroNota,
    required String pdfUrl,
    required String xmlUrl,
    Uint8List? pdfBytesCache,
    Uint8List? xmlBytesCache,
    PlanoCobranca? plano,
    List<ParcelaCobranca>? parcelasOverride,
    Map<int, Uint8List>? boletosPdfCache,
  }) async {
    // 1. Busca inteligente do cliente com fallback em cache local e CNPJ
    DadosCliente? cliCad = _buscarClienteDoServico(servico);
    final String cliNome = (servico['cliente'] ?? 'Cliente').toString().trim();
    final String numOS = _extrairNumeroOS(servico);

    if (cliCad == null || (cliCad.email.isEmpty && cliCad.administradoraEmail.isEmpty)) {
      try {
        final locais = await CacheOffline.carregarClientesLocal();
        final docLimpo = (servico['cpf_cnpj'] ?? plano?.cpfCnpj ?? '').toString().replaceAll(RegExp(r'\D'), '').trim();
        if (docLimpo.isNotEmpty) {
          cliCad = locais.where((c) => c.documento.replaceAll(RegExp(r'\D'), '').trim() == docLimpo).firstOrNull;
        }
        if (cliCad == null && cliNome.isNotEmpty) {
          final cNorm = cliNome.toLowerCase();
          cliCad = locais.where((c) {
            final nc = c.nome.toLowerCase();
            return nc == cNorm || nc.contains(cNorm) || cNorm.contains(nc);
          }).firstOrNull;
        }
      } catch (_) {}
    }

    // Busca Inteligente de Clientes: Cache Local primeiro (0ms) e Supabase como contingencia
    final bool faltaEmailCad = cliCad == null || (cliCad.email.trim().isEmpty && cliCad.administradoraEmail.trim().isEmpty);
    final bool faltaZapCad = cliCad == null || (cliCad.telefone.trim().isEmpty && cliCad.zeladorWhatsapp.trim().isEmpty && cliCad.administradoraWhatsapp.trim().isEmpty);
    if (faltaEmailCad || faltaZapCad) {
      try {
        final docB = (cliCad?.documento ?? servico['cpf_cnpj'] ?? plano?.cpfCnpj ?? servico['documento'] ?? '').toString().trim();
        final docDigits = docB.replaceAll(RegExp(r'[^0-9]'), '');
        final cliNomeNorm = cliNome.trim().toLowerCase();

        // 1. Busca no cache local offline (rapido e infalivel)
        final clientesLocais = await CacheOffline.carregarClientesLocal();
        DadosCliente? achadoLocal;
        for (final c in clientesLocais) {
          final cDoc = c.documento.replaceAll(RegExp(r'[^0-9]'), '');
          final cNome = c.nome.trim().toLowerCase();
          if (docDigits.isNotEmpty && cDoc.isNotEmpty && cDoc == docDigits) {
            achadoLocal = c;
            break;
          }
          if (cliNomeNorm.isNotEmpty && (cNome == cliNomeNorm || cNome.contains(cliNomeNorm) || cliNomeNorm.contains(cNome))) {
            achadoLocal = c;
            break;
          }
        }
        if (achadoLocal != null) {
          cliCad = achadoLocal;
        }

        // 2. Se nao encontrou no cache local, busca no Supabase
        if (cliCad == null) {
          dynamic cliDb;
          if (docDigits.isNotEmpty) {
            cliDb = await supabase.from('clientes').select().or('cpf_cnpj.eq.$docB,documento.eq.$docB').maybeSingle().timeout(const Duration(seconds: 4));
          }
          if (cliDb == null && cliNome.isNotEmpty) {
            cliDb = await supabase.from('clientes').select().ilike('nome', '%$cliNome%').limit(1).maybeSingle().timeout(const Duration(seconds: 4));
          }
          if (cliDb is Map) {
            cliCad = DadosCliente.fromMap(Map<String, dynamic>.from(cliDb));
          }
        }
      } catch (_) {}
    }

    final String emailAdm = (cliCad?.administradoraEmail ?? '').trim();
    final String emailCli = (cliCad?.email ?? '').trim().isNotEmpty
        ? cliCad!.email.trim()
        : (plano?.emailCliente ?? servico['email'] ?? '').toString().trim();

    final String whatsSindico = (cliCad?.telefone ?? '').trim().isNotEmpty
        ? cliCad!.telefone.trim()
        : (servico['telefone'] ?? '').toString().trim();
    final String nomeSindico = (cliCad?.responsavel ?? '').trim().isNotEmpty ? cliCad!.responsavel.trim() : 'Síndico';

    final String whatsZelador = (cliCad?.zeladorWhatsapp ?? '').trim();
    final String nomeZelador = (cliCad?.zelador ?? '').trim().isNotEmpty ? cliCad!.zelador.trim() : 'Zelador';

    final String whatsAdm = (cliCad?.administradoraWhatsapp ?? '').trim();
    final String nomeAdm = (cliCad?.administradora ?? '').trim().isNotEmpty ? cliCad!.administradora.trim() : 'Administradora';

    bool enviarParaEmailAdm = emailAdm.isNotEmpty;
    bool enviarParaEmailCli = emailCli.isNotEmpty && emailCli.toLowerCase() != emailAdm.toLowerCase();

    String montarListaEmailsSelecionados() {
      final List<String> lista = [];
      if (enviarParaEmailAdm && emailAdm.isNotEmpty) lista.add(emailAdm);
      if (enviarParaEmailCli && emailCli.isNotEmpty && !lista.contains(emailCli)) lista.add(emailCli);
      return lista.join(', ');
    }

    final emailCtrl = TextEditingController(text: montarListaEmailsSelecionados());

    bool zapSindicoSel = whatsSindico.isNotEmpty;
    bool zapZeladorSel = whatsZelador.isNotEmpty;
    bool zapAdmSel = whatsAdm.isNotEmpty;

    List<Map<String, String>> obterZapsSelecionados() {
      final List<Map<String, String>> selecionados = [];
      if (zapSindicoSel && whatsSindico.isNotEmpty) {
        selecionados.add({'cargo': 'Síndico', 'nome': nomeSindico, 'fone': whatsSindico, 'icone': '👔'});
      }
      if (zapZeladorSel && whatsZelador.isNotEmpty) {
        selecionados.add({'cargo': 'Zelador', 'nome': nomeZelador, 'fone': whatsZelador, 'icone': '🔧'});
      }
      if (zapAdmSel && whatsAdm.isNotEmpty) {
        selecionados.add({'cargo': 'Administradora', 'nome': nomeAdm, 'fone': whatsAdm, 'icone': '🏢'});
      }
      return selecionados;
    }

    final whatsCtrl = TextEditingController(text: whatsSindico.isNotEmpty ? whatsSindico : (whatsAdm.isNotEmpty ? whatsAdm : whatsZelador));

    String nfNumLimpo = numeroNota.trim();
    String pdfUrlAtivo = pdfUrl.trim();
    String xmlUrlAtivo = xmlUrl.trim();
    String idNotaAtivo = (plano?.notaIdApi ?? '').trim();

    // Se o número da nota for um UUID longo (mais de 20 dígitos/traços), é ID da Notaas
    final bool numEhUuid = nfNumLimpo.length >= 25 && nfNumLimpo.contains('-');
    if (numEhUuid && idNotaAtivo.isEmpty) {
      idNotaAtivo = nfNumLimpo;
    }

    final cfgAtual = await ServicoFiscalBancario.carregarConfig();

    // Busca automática na Notaas se a URL ainda não estiver gravada
    if (pdfUrlAtivo.isEmpty) {
      try {
        final listaRec = await ServicoFiscalBancario.listarNotasRecentesNotaas(cfgAtual);
        final osDigits = numOS.replaceAll(RegExp(r'[^0-9]'), '');
        final docCliDigits = (cliCad?.documento ?? plano?.cpfCnpj ?? servico['cpf_cnpj'] ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');
        Map<String, dynamic>? matchNota;
        for (final n in listaRec) {
          final nNum = (n['numero'] ?? '').toString().trim();
          final nRef = (n['referencia'] ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');
          final nDoc = (n['documento'] ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');
          final nId = (n['id'] ?? '').toString().trim();
          if ((idNotaAtivo.isNotEmpty && nId == idNotaAtivo) ||
              (nfNumLimpo.isNotEmpty && !numEhUuid && nNum == nfNumLimpo) ||
              (osDigits.isNotEmpty && nRef.isNotEmpty && nRef == osDigits) ||
              (docCliDigits.isNotEmpty && nDoc == docCliDigits)) {
            matchNota = n;
            break;
          }
        }
        if (matchNota != null) {
          idNotaAtivo = (matchNota['id'] ?? '').toString();
          final numReal = (matchNota['numero'] ?? '').toString().trim();
          if (numReal.isNotEmpty && numReal.length < 20) {
            nfNumLimpo = numReal;
          }
          pdfUrlAtivo = (matchNota['pdfUrl'] ?? '').toString();
          xmlUrlAtivo = (matchNota['xmlUrl'] ?? '').toString();
        }
      } catch (_) {}
    }

        final List<ParcelaCobranca> todasParcelas = List<ParcelaCobranca>.from(parcelasOverride ?? plano?.parcelas ?? []);

    // Auto-recuperacao de boleto ja emitido no Sicredi caso o banco local/nuvem tenha perdido a linha digitavel
    if (todasParcelas.every((p) => p.linhaDigitavel.trim().isEmpty) && cfgAtual.temSicredi) {
      final osDig = numOS.replaceAll(RegExp(r'[^0-9]'), '');
      final candidatosSn = <String>[
        if (!RegExp(r'-').hasMatch(nfNumLimpo) && nfNumLimpo.isNotEmpty) ...['nf$nfNumLimpo', 'nf$nfNumLimpo-1'],
        if (osDig.isNotEmpty) '${osDig}P1',
      ];
      for (final sn in candidatosSn) {
        final achado = await ServicoFiscalBancario.consultarBoletoPorSeuNumero(cfgAtual, sn);
        if (achado != null && (achado['linhaDigitavel'] ?? '').toString().trim().isNotEmpty) {
          if (todasParcelas.isEmpty) {
            todasParcelas.add(ParcelaCobranca(
              numero: 1,
              valor: double.tryParse((achado['valorNominal'] ?? servico['valor_unitario'] ?? 0).toString()) ?? 0.0,
              vencimento: DateFormat('dd/MM/yyyy').format(DateTime.now().add(const Duration(days: 7))),
              linhaDigitavel: achado['linhaDigitavel'].toString().trim(),
              qrCodePix: (achado['qrCode'] ?? '').toString().trim(),
            ));
          } else {
            todasParcelas.first.linhaDigitavel = achado['linhaDigitavel'].toString().trim();
            if ((achado['qrCode'] ?? '').toString().trim().isNotEmpty) {
              todasParcelas.first.qrCodePix = achado['qrCode'].toString().trim();
            }
          }
          break;
        }
      }
    }
    final Map<int, Uint8List> boletosEmMem = Map<int, Uint8List>.from(boletosPdfCache ?? const {});
    final List<ParcelaCobranca> parcelasComBoleto = todasParcelas
        .where((p) => p.linhaDigitavel.trim().isNotEmpty || boletosEmMem.containsKey(p.numero))
        .toList();
    final bool temBoleto = parcelasComBoleto.isNotEmpty;

    bool incluirNF = true;
    bool incluirBoleto = temBoleto;

    Uint8List? pdfEmMem = pdfBytesCache;
    Uint8List? xmlEmMem = xmlBytesCache;
    bool carregandoArq = false;

    Future<Uint8List?> obterPdf() async {
      if (pdfEmMem != null && pdfEmMem!.isNotEmpty) return pdfEmMem;
      if (pdfUrlAtivo.trim().isEmpty) return null;
      pdfEmMem = await ServicoFiscalBancario.baixarArquivoNotaas(cfgAtual, pdfUrlAtivo);
      return pdfEmMem;
    }

    Future<Uint8List?> obterXml() async {
      if (xmlEmMem != null && xmlEmMem!.isNotEmpty) return xmlEmMem;
      if (xmlUrlAtivo.trim().isEmpty) return null;
      xmlEmMem = await ServicoFiscalBancario.baixarArquivoNotaas(cfgAtual, xmlUrlAtivo);
      return xmlEmMem;
    }

    Future<List<Map<String, dynamic>>> obterPdfsBoletos() async {
      final List<Map<String, dynamic>> lista = [];
      final int totP = todasParcelas.isNotEmpty ? todasParcelas.length : parcelasComBoleto.length;
      for (final p in parcelasComBoleto) {
        Uint8List? b = boletosEmMem[p.numero];
        if ((b == null || b.isEmpty) && p.linhaDigitavel.trim().isNotEmpty) {
          b = await ServicoFiscalBancario.baixarPdfBoletoSicredi(cfgAtual, p.linhaDigitavel);
          if (b != null && b.isNotEmpty) boletosEmMem[p.numero] = b;
        }
        if (b != null && b.isNotEmpty) {
          final nomeB = CobrancaHelper.montarNomeArquivoAutomatico(
            prefixo: 'BOLETO_SICREDI',
            clienteNome: cliNome,
            numeroNota: !numEhUuid ? nfNumLimpo : 'OFICIAL',
            numeroOS: numOS,
            parcela: p,
            totalParcelas: totP,
          );
          lista.add({'bytes': b, 'nome': nomeB, 'mime': 'application/pdf'});
        }
      }
      return lista;
    }

    final nomeBase = CobrancaHelper.sanitizarNomeArquivo(cliNome);
    final nfSufixo = (!numEhUuid && nfNumLimpo.isNotEmpty) ? CobrancaHelper.sanitizarNomeArquivo(nfNumLimpo) : 'OFICIAL';
    final osLimpa = numOS.isNotEmpty ? '_${CobrancaHelper.sanitizarNomeArquivo(numOS)}' : '';
    final nomeArqPdf = 'DANFSE_NF_${nfSufixo}_${nomeBase}$osLimpa.pdf';
    final nomeArqXml = 'XML_NF_${nfSufixo}_${nomeBase}$osLimpa.xml';

    // Assunto padronizado sem UUIDs longos
    String montarAssuntoEmail() {
      final refTxt = numOS.isNotEmpty ? ' (Ref. O.S. #$numOS)' : '';
      if (incluirNF && incluirBoleto) {
        return 'NF + Boleto(s) - $cliNome$refTxt';
      } else if (incluirNF) {
        return 'NF - $cliNome$refTxt';
      } else {
        return 'Boleto(s) para Pagamento - $cliNome$refTxt';
      }
    }

    // Corpo limpo e objetivo SEM links (documentos enviados exclusivamente como anexos PDF)
    String montarCorpoEmail() {
      final sb = StringBuffer('Prezados,\n\nSegue(m) em anexo o(s) documento(s) oficial(is) referente(s) aos serviços prestados pela Eletro Heinzen para $cliNome${numOS.isNotEmpty ? ' (Ref. O.S. #$numOS)' : ''}:');
      if (incluirNF) {
        final rotuloNota = (!numEhUuid && nfNumLimpo.isNotEmpty) ? 'Nº $nfNumLimpo' : 'Oficial Autorizada';
        sb.write('\n\n- Nota Fiscal de Serviço (NFS-e $rotuloNota) em anexo (PDF/XML).');
      }
      if (incluirBoleto && parcelasComBoleto.isNotEmpty) {
        final totP = todasParcelas.isNotEmpty ? todasParcelas.length : parcelasComBoleto.length;
        sb.write('\n\n- Boleto(s) Bancário(s) em PDF anexado(s):');
        for (final p in parcelasComBoleto) {
          final vStr = p.valor.toStringAsFixed(2).replaceAll('.', ',');
          sb.write('\n  • Parcela ${p.numero}/$totP | Vencimento: ${p.vencimento} | Valor: R\$ $vStr');
        }
      }
      sb.write('\n\nQualquer dúvida, permanecemos à disposição.\n\nAtenciosamente,\nEletro Heinzen');
      return sb.toString();
    }

    // Mensagem limpa para WhatsApp SEM links (documentos enviados como arquivos PDF reais)
    String montarTextoWhats({String? nomeDest}) {
      final saudacao = nomeDest != null && nomeDest.isNotEmpty ? 'Olá, $nomeDest! ' : 'Olá! ';
      final sb = StringBuffer('${saudacao}Segue em anexo o faturamento da *Eletro Heinzen* referente a *$cliNome*${numOS.isNotEmpty ? ' (O.S. #$numOS)' : ''}:');
      if (incluirNF) {
        final rotuloNota = (!numEhUuid && nfNumLimpo.isNotEmpty) ? 'Nº $nfNumLimpo' : 'Oficial';
        sb.write('\n\n📄 *Nota Fiscal NFS-e $rotuloNota* (PDF em anexo)');
      }
      if (incluirBoleto && parcelasComBoleto.isNotEmpty) {
        final totP = todasParcelas.isNotEmpty ? todasParcelas.length : parcelasComBoleto.length;
        for (final p in parcelasComBoleto) {
          final vStr = p.valor.toStringAsFixed(2).replaceAll('.', ',');
          sb.write('\n🏦 *Boleto ${p.numero}/$totP* • Vencimento: ${p.vencimento} • Valor: R\$ $vStr (PDF em anexo)');
        }
      }
      sb.write('\n\nQualquer dúvida estamos à disposição!');
      return sb.toString();
    }

        Future<List<Map<String, dynamic>>> baixarArquivosSelecionadosNoAparelho() async {
      final List<Map<String, dynamic>> selecionados = [];
      if (incluirNF) {
        final b = await obterPdf();
        final x = await obterXml();
        if (b != null && b.isNotEmpty) selecionados.add({'bytes': b, 'nome': nomeArqPdf, 'mime': 'application/pdf'});
        if (x != null && x.isNotEmpty) selecionados.add({'bytes': x, 'nome': nomeArqXml, 'mime': 'application/xml'});
      }
      if (incluirBoleto) {
        selecionados.addAll(await obterPdfsBoletos());
      }
      return selecionados;
    }

    if (!mounted) return;
    showDialog(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setN) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corVerdeWhats, width: 1.5)),
          title: Row(
            children: [
              const Icon(Icons.verified_rounded, color: corVerdeWhats, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Enviar / Baixar PDF (${!numEhUuid && nfNumLimpo.isNotEmpty ? "NF Nº $nfNumLimpo" : "Nota Fiscal"}${temBoleto ? " + Boleto" : ""})',
                  style: const TextStyle(color: corVerdeWhats, fontSize: 14.5, fontWeight: FontWeight.bold),
                ),
              ),
              IconButton(icon: const Icon(Icons.close, color: Colors.grey, size: 18), onPressed: () => Navigator.pop(dCtx)),
            ],
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Condomínio: $cliNome', style: const TextStyle(color: corTextoClaro, fontWeight: FontWeight.bold, fontSize: 13.5)),
                  if (numOS.isNotEmpty) Text('Referência: #$numOS', style: const TextStyle(color: Colors.orangeAccent, fontSize: 11.5, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  // 1. ESCOLHA RÁPIDA: SÓ NOTA | SÓ BOLETO | OS 2 JUNTOS
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF142030),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: corCianoEletrico.withOpacity(0.5)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('1. MARQUE O QUE DESEJA BAIXAR E ENVIAR (EM PDF):', style: TextStyle(color: corCianoEletrico, fontSize: 10.5, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            ChoiceChip(
                              label: const Text('📄 Só Nota Fiscal (PDF)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                              selected: incluirNF && !incluirBoleto,
                              selectedColor: Colors.amberAccent,
                              onSelected: (_) => setN(() {
                                incluirNF = true;
                                incluirBoleto = false;
                              }),
                            ),
                            ChoiceChip(
                              label: const Text('🏦 Só Boleto (PDF)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                              selected: !incluirNF && incluirBoleto,
                              selectedColor: Colors.orangeAccent,
                              onSelected: temBoleto
                                  ? (_) => setN(() {
                                        incluirNF = false;
                                        incluirBoleto = true;
                                      })
                                  : null,
                            ),
                            ChoiceChip(
                              label: const Text('✅ Os 2 Juntos (Nota + Boleto PDF)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                              selected: incluirNF && incluirBoleto,
                              selectedColor: corVerdeWhats,
                              onSelected: temBoleto
                                  ? (_) => setN(() {
                                        incluirNF = true;
                                        incluirBoleto = true;
                                      })
                                  : null,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        CheckboxListTile(
                          value: incluirNF,
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          contentPadding: EdgeInsets.zero,
                          activeColor: Colors.amberAccent,
                          checkColor: Colors.black,
                          title: Text('Nota Fiscal NFS-e ${!numEhUuid && nfNumLimpo.isNotEmpty ? "Nº $nfNumLimpo " : ""}(DANFSe PDF + XML)', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: corTextoClaro)),
                          onChanged: (v) => setN(() => incluirNF = v ?? false),
                        ),
                        CheckboxListTile(
                          value: incluirBoleto,
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          contentPadding: EdgeInsets.zero,
                          activeColor: Colors.orangeAccent,
                          checkColor: Colors.black,
                          title: Text('Boleto(s) em PDF${temBoleto ? " (${parcelasComBoleto.length}x)" : " (nenhum boleto API registrado)"}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: temBoleto ? corTextoClaro : Colors.grey)),
                          onChanged: temBoleto ? (v) => setN(() => incluirBoleto = v ?? false) : null,
                        ),
                      ],
                    ),
                  ),
                  if (carregandoArq)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: LinearProgressIndicator(color: corCianoEletrico),
                    ),
                  const SizedBox(height: 10),
                  // BOTÃO DIRETO PARA BAIXAR NO COMPUTADOR / CELULAR
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.amberAccent), foregroundColor: Colors.amberAccent, padding: const EdgeInsets.symmetric(vertical: 10)),
                      icon: const Icon(Icons.download_rounded, size: 17),
                      label: Text(
                        incluirNF && incluirBoleto
                            ? 'Baixar DANFSe (PDF) + Boleto(s) no Aparelho'
                            : (incluirBoleto ? 'Baixar PDF do(s) Boleto(s) no Aparelho' : 'Baixar DANFSe (PDF) + XML no Aparelho'),
                        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                      ),
                      onPressed: carregandoArq
                          ? null
                          : () async {
                              setN(() => carregandoArq = true);
                              final arqs = await baixarArquivosSelecionadosNoAparelho();
                              setN(() => carregandoArq = false);
                              if (arqs.isNotEmpty) {
                                await ServicoArquivoUniversal.compartilharVariosArquivos(arqs, 'Documentos Fiscais - $cliNome');
                              } else if (dCtx.mounted) {
                                ScaffoldMessenger.of(dCtx).showSnackBar(
                                  const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ PDF ainda não encontrado na API. Verifique a emissão.')),
                                );
                              }
                            },
                    ),
                  ),
                  const SizedBox(height: 14),
                  // 2. ENVIAR PELO GMAIL (SELETOR COMPACTO DE E-MAILS)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(color: const Color(0xFF102030), borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.lightBlueAccent.withOpacity(0.4))),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.mark_email_read_rounded, color: Colors.lightBlueAccent, size: 16),
                            const SizedBox(width: 5),
                            const Expanded(child: Text('2. ENVIAR PELO GMAIL:', style: TextStyle(color: Colors.lightBlueAccent, fontSize: 10.5, fontWeight: FontWeight.bold))),
                            if (emailAdm.isNotEmpty || emailCli.isNotEmpty)
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.lightBlueAccent), visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2)),
                                icon: const Icon(Icons.tune_rounded, size: 12, color: Colors.lightBlueAccent),
                                label: const Text('Escolher E-mails', style: TextStyle(fontSize: 10.5, color: Colors.lightBlueAccent)),
                                onPressed: () {
                                  showDialog(
                                    context: dCtx,
                                    builder: (bCtx) => StatefulBuilder(
                                      builder: (bCtx, setB) => AlertDialog(
                                        backgroundColor: corCardFundo,
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Colors.lightBlueAccent)),
                                        title: const Text('Marque os E-mails Destino', style: TextStyle(color: Colors.lightBlueAccent, fontSize: 13, fontWeight: FontWeight.bold)),
                                        content: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (emailAdm.isNotEmpty)
                                              CheckboxListTile(
                                                value: enviarParaEmailAdm,
                                                dense: true,
                                                activeColor: Colors.lightBlueAccent,
                                                title: Text('🏢 Adm: $emailAdm', style: const TextStyle(fontSize: 11, color: Colors.white)),
                                                onChanged: (v) {
                                                  setB(() => enviarParaEmailAdm = v ?? false);
                                                  setN(() => emailCtrl.text = montarListaEmailsSelecionados());
                                                },
                                              ),
                                            if (emailCli.isNotEmpty)
                                              CheckboxListTile(
                                                value: enviarParaEmailCli,
                                                dense: true,
                                                activeColor: Colors.lightBlueAccent,
                                                title: Text('✉️ Condomínio: $emailCli', style: const TextStyle(fontSize: 11, color: Colors.white)),
                                                onChanged: (v) {
                                                  setB(() => enviarParaEmailCli = v ?? false);
                                                  setN(() => emailCtrl.text = montarListaEmailsSelecionados());
                                                },
                                              ),
                                          ],
                                        ),
                                        actions: [
                                          TextButton(
                                            child: const Text('Marcar Todos', style: TextStyle(fontSize: 11, color: Colors.lightBlueAccent)),
                                            onPressed: () {
                                              setB(() { enviarParaEmailAdm = true; enviarParaEmailCli = true; });
                                              setN(() => emailCtrl.text = montarListaEmailsSelecionados());
                                            },
                                          ),
                                          ElevatedButton(
                                            style: ElevatedButton.styleFrom(backgroundColor: Colors.lightBlueAccent, foregroundColor: Colors.black),
                                            child: const Text('OK'),
                                            onPressed: () => Navigator.pop(bCtx),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: emailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(labelText: 'E-mail(s) Destino (separados por vírgula)', isDense: true),
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(backgroundColor: Colors.lightBlueAccent, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 9)),
                            icon: const Icon(Icons.email_rounded, size: 16),
                            label: const Text('✉️ Enviar PDF(s) por E-mail', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                            onPressed: carregandoArq
                                ? null
                                : () async {
                                    if (!incluirNF && !incluirBoleto) {
                                      ScaffoldMessenger.of(dCtx).showSnackBar(const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Marque Nota Fiscal e/ou Boleto acima!')));
                                      return;
                                    }

                                    // Validacao obrigatoria do(s) destinatario(s) antes de iniciar o envio
                                    final rawDest = emailCtrl.text.trim();
                                    final listaEmails = rawDest
                                        .split(RegExp(r'[,;\s]+'))
                                        .map((e) => e.trim())
                                        .where((e) => e.isNotEmpty)
                                        .toSet()
                                        .toList();

                                    if (listaEmails.isEmpty) {
                                      ScaffoldMessenger.of(dCtx).showSnackBar(
                                        const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Informe ou selecione ao menos um e-mail destinatário!')),
                                      );
                                      return;
                                    }

                                    final regexEmail = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
                                    final invalidos = listaEmails.where((e) => !regexEmail.hasMatch(e)).toList();
                                    if (invalidos.isNotEmpty) {
                                      ScaffoldMessenger.of(dCtx).showSnackBar(
                                        SnackBar(backgroundColor: Colors.redAccent, content: Text('⚠️ E-mail inválido: ${invalidos.join(", ")}')),
                                      );
                                      return;
                                    }

                                    final dest = listaEmails.join(', ');
                                    emailCtrl.text = dest;

                                    final assunto = montarAssuntoEmail();
                                    final corpo = montarCorpoEmail();
                                    setN(() => carregandoArq = true);
                                    final anexos = await baixarArquivosSelecionadosNoAparelho();
                                    setN(() => carregandoArq = false);

                                    if (anexos.isEmpty) {
                                      if (dCtx.mounted) {
                                        ScaffoldMessenger.of(dCtx).showSnackBar(
                                          const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Nenhum arquivo PDF/XML encontrado para anexar.')),
                                        );
                                      }
                                      return;
                                    }

                                    await ServicoArquivoUniversal.enviarEmailComAnexos(
                                      destinatarios: listaEmails,
                                      assunto: assunto,
                                      corpo: corpo,
                                      arquivos: anexos,
                                    );
                                    if (dCtx.mounted) {
                                      ScaffoldMessenger.of(dCtx).showSnackBar(
                                        SnackBar(
                                          backgroundColor: corCianoEletrico,
                                          content: Text('✉️ E-mail aberto para $dest com ${anexos.length} PDF(s) em anexo real (zero links).'),
                                        ),
                                      );
                                    }
                                  },
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  // 3. ENVIAR PELO WHATSAPP (ANEXOS PDF REAIS - ZERO LINKS)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF102618),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: corVerdeWhats.withOpacity(0.4)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.chat_rounded, color: corVerdeWhats, size: 16),
                            const SizedBox(width: 5),
                            const Expanded(child: Text('3. ENVIAR PELO WHATSAPP:', style: TextStyle(color: corVerdeWhats, fontSize: 10.5, fontWeight: FontWeight.bold))),
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(side: const BorderSide(color: corVerdeWhats), visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2)),
                              icon: const Icon(Icons.tune_rounded, size: 12, color: corVerdeWhats),
                              label: Text('${obterZapsSelecionados().length} contato(s)', style: const TextStyle(fontSize: 10.5, color: corVerdeWhats)),
                              onPressed: () {
                                showDialog(
                                  context: dCtx,
                                  builder: (zCtx) => StatefulBuilder(
                                    builder: (zCtx, setZ) => AlertDialog(
                                      backgroundColor: corCardFundo,
                                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: corVerdeWhats)),
                                      title: const Text('Marque os Contatos de WhatsApp', style: TextStyle(color: corVerdeWhats, fontSize: 13, fontWeight: FontWeight.bold)),
                                      content: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (whatsSindico.isNotEmpty)
                                            CheckboxListTile(
                                              value: zapSindicoSel,
                                              dense: true,
                                              activeColor: corVerdeWhats,
                                              title: Text('👔 Síndico: $nomeSindico', style: const TextStyle(fontSize: 11, color: Colors.white)),
                                              subtitle: Text(whatsSindico, style: const TextStyle(fontSize: 10, color: Colors.grey)),
                                              onChanged: (v) {
                                                setZ(() => zapSindicoSel = v ?? false);
                                                setN(() { if (v == true) whatsCtrl.text = whatsSindico; });
                                              },
                                            ),
                                          if (whatsZelador.isNotEmpty)
                                            CheckboxListTile(
                                              value: zapZeladorSel,
                                              dense: true,
                                              activeColor: Colors.amberAccent,
                                              title: Text('🔧 Zelador: $nomeZelador', style: const TextStyle(fontSize: 11, color: Colors.white)),
                                              subtitle: Text(whatsZelador, style: const TextStyle(fontSize: 10, color: Colors.grey)),
                                              onChanged: (v) {
                                                setZ(() => zapZeladorSel = v ?? false);
                                                setN(() { if (v == true) whatsCtrl.text = whatsZelador; });
                                              },
                                            ),
                                          if (whatsAdm.isNotEmpty)
                                            CheckboxListTile(
                                              value: zapAdmSel,
                                              dense: true,
                                              activeColor: Colors.purpleAccent,
                                              title: Text('🏢 Adm: $nomeAdm', style: const TextStyle(fontSize: 11, color: Colors.white)),
                                              subtitle: Text(whatsAdm, style: const TextStyle(fontSize: 10, color: Colors.grey)),
                                              onChanged: (v) {
                                                setZ(() => zapAdmSel = v ?? false);
                                                setN(() { if (v == true) whatsCtrl.text = whatsAdm; });
                                              },
                                            ),
                                        ],
                                      ),
                                      actions: [
                                        TextButton(
                                          child: const Text('Marcar Todos', style: TextStyle(fontSize: 11, color: corVerdeWhats)),
                                          onPressed: () {
                                            setZ(() { zapSindicoSel = whatsSindico.isNotEmpty; zapZeladorSel = whatsZelador.isNotEmpty; zapAdmSel = whatsAdm.isNotEmpty; });
                                            setN(() {});
                                          },
                                        ),
                                        ElevatedButton(
                                          style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white),
                                          child: const Text('OK'),
                                          onPressed: () => Navigator.pop(zCtx),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        TextField(
                          controller: whatsCtrl,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(labelText: 'WhatsApp Destino (número ativo)', isDense: true),
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 9)),
                            icon: const Icon(Icons.attach_file_rounded, size: 16),
                            label: Text(
                              obterZapsSelecionados().length > 1
                                  ? '🟢 Enviar PDFs Anexados no WhatsApp (${obterZapsSelecionados().length} contatos)'
                                  : '🟢 Enviar PDF(s) Anexado(s) no WhatsApp',
                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                            ),
                            onPressed: carregandoArq
                                ? null
                                : () async {
                                    if (!incluirNF && !incluirBoleto) {
                                      ScaffoldMessenger.of(dCtx).showSnackBar(const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Marque Nota Fiscal e/ou Boleto acima!')));
                                      return;
                                    }

                                    final listaDestinatarios = obterZapsSelecionados();
                                    final digitado = whatsCtrl.text.trim();
                                    final digDigitado = digitado.replaceAll(RegExp(r'[^0-9]'), '');
                                    if (digDigitado.isNotEmpty) {
                                      final jaNaLista = listaDestinatarios.any((d) => d['fone']!.replaceAll(RegExp(r'[^0-9]'), '') == digDigitado);
                                      if (!jaNaLista) {
                                        if (listaDestinatarios.length <= 1) {
                                          listaDestinatarios
                                            ..clear()
                                            ..add({'cargo': 'Contato', 'nome': cliNome, 'fone': digitado, 'icone': '📱'});
                                        } else {
                                          listaDestinatarios.add({'cargo': 'Contato', 'nome': cliNome, 'fone': digitado, 'icone': '📱'});
                                        }
                                      }
                                    }

                                    final destinatariosValidos = listaDestinatarios.where((d) {
                                      final dig = (d['fone'] ?? '').replaceAll(RegExp(r'[^0-9]'), '');
                                      return dig.length >= 10;
                                    }).toList();

                                    if (destinatariosValidos.isEmpty) {
                                      ScaffoldMessenger.of(dCtx).showSnackBar(
                                        const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Informe ou selecione um número de WhatsApp válido (com DDD)!')),
                                      );
                                      return;
                                    }

                                    setN(() => carregandoArq = true);
                                    final arquivosZap = (await baixarArquivosSelecionadosNoAparelho())
                                        .where((a) => (a['nome'] as String).toLowerCase().endsWith('.pdf'))
                                        .toList();
                                    setN(() => carregandoArq = false);

                                    if (arquivosZap.isEmpty) {
                                      if (dCtx.mounted) {
                                        ScaffoldMessenger.of(dCtx).showSnackBar(
                                          const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Nenhum arquivo PDF disponível para anexar no WhatsApp.')),
                                        );
                                      }
                                      return;
                                    }

                                    final primeiro = destinatariosValidos.first;
                                    final textoZap = montarTextoWhats(nomeDest: primeiro['nome']);
                                    final foneLimpo = primeiro['fone']!.replaceAll(RegExp(r'[^0-9]'), '');

                                    if (!kIsWeb) {
                                      // Android: dispara direto para o contato marcado com o PDF real em anexo
                                      await ServicoArquivoUniversal.compartilharWhatsApp(
                                        telefone: foneLimpo,
                                        texto: textoZap,
                                        arquivos: arquivosZap,
                                      );
                                    } else {
                                      // Web Desktop: baixa os PDFs reais e abre direto no chat do contato
                                      await ServicoArquivoUniversal.compartilharWhatsApp(
                                        telefone: foneLimpo,
                                        texto: textoZap,
                                        arquivos: arquivosZap,
                                      );
                                      if (dCtx.mounted) {
                                        ScaffoldMessenger.of(dCtx).showSnackBar(
                                          SnackBar(
                                            backgroundColor: corVerdeWhats,
                                            duration: const Duration(seconds: 6),
                                            content: Text(
                                              '📎 ${arquivosZap.length} PDF(s) salvos na barra de downloads e chat aberto (${primeiro['nome']}). Arraste o PDF para a conversa para anexar.',
                                            ),
                                          ),
                                        );
                                      }
                                    }
                                  },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  final Set<String> _boletosConsultadosSessao = {};
  bool _verificandoBaixasSicredi = false;

  void _registrarAlertaCobrancaCentral({
    required String chaveUnica,
    required String numeroOS,
    required String cliente,
    required ParcelaCobranca parcela,
    required String tituloEvento,
    required String detalhe,
  }) {
    final lista = List<NotificacaoCentralItem>.from(ServicoAgendaNotificacoes.centralNotificacoes.value);
    if (lista.any((x) => x.idUnico == chaveUnica)) return;
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    lista.insert(
      0,
      NotificacaoCentralItem(
        idUnico: chaveUnica,
        numeroOS: numeroOS.isNotEmpty ? numeroOS : parcela.identificadorExibicao,
        cliente: cliente,
        servico: '$tituloEvento • ${parcela.identificadorExibicao} • ${moeda.format(parcela.valor)} • Origem: ${parcela.rotuloOrigem}\n$detalhe',
        dataTexto: parcela.vencimento,
        horaTexto: parcela.rotuloOrigem,
        tipoAtendimento: 'Cobrança (${parcela.rotuloOrigem})',
        rotuloAviso: tituloEvento,
        criadaEm: DateTime.now(),
      ),
    );
    ServicoAgendaNotificacoes.centralNotificacoes.value = lista;
  }

  Future<void> _verificarBaixasAutomaticasSicredi(List<Map<String, dynamic>> listaReceber) async {
    if (_verificandoBaixasSicredi) return;
    final pendentesConsulta = <Map<String, dynamic>>[];
    for (final s in listaReceber) {
      final pl = CobrancaHelper.extrairPlano((s['descricao'] ?? '').toString());
      if (pl == null) continue;
      if (pl.parcelas.any((p) => !p.paga && p.nossoNumero.trim().isNotEmpty && !_boletosConsultadosSessao.contains(p.nossoNumero.trim()))) {
        pendentesConsulta.add(s);
      }
    }
    if (pendentesConsulta.isEmpty) return;

    _verificandoBaixasSicredi = true;
    try {
      final cfg = await ServicoFiscalBancario.carregarConfig();
      if (!cfg.temSicredi) return;
      final hojeKey = DateFormat('yyyy-MM-dd').format(DateTime.now());
      final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

      for (final s in pendentesConsulta) {
        final pl = CobrancaHelper.extrairPlano((s['descricao'] ?? '').toString());
        if (pl == null) continue;
        final cliNome = (s['cliente'] ?? 'Cliente').toString();
        final numOS = _extrairNumeroOS(s);
        bool houveAlteracao = false;
        bool algumaBaixada = false;

        for (final p in pl.parcelas) {
          final nn = p.nossoNumero.trim();
          if (p.paga || nn.isEmpty || _boletosConsultadosSessao.contains(nn)) continue;

          final resLiq = await ServicoFiscalBancario.consultarLiquidacaoBoletoSicredi(cfg, nn);
          final bool okConsulta = resLiq != null && resLiq['sucessoConsulta'] == true;
          final agoraStr = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());

          if (!okConsulta) {
            // Falha temporaria da API: NAO trava em _boletosConsultadosSessao para permitir reprocessamento!
            final err = (resLiq?['erroMensagem'] ?? 'Falha temporária na API Sicredi').toString();
            p.erroUltimaConsulta = err;
            p.ultimaConsultaApi = agoraStr;
            p.registrarEvento('Falha na consulta API Sicredi: $err');
            houveAlteracao = true;

            _registrarAlertaCobrancaCentral(
              chaveUnica: 'bol_erro_${nn}_$hojeKey',
              numeroOS: numOS,
              cliente: cliNome,
              parcela: p,
              tituloEvento: 'Falha Sincronização API',
              detalhe: 'Erro ao consultar Sicredi ($err). Será reprocessado automaticamente.',
            );
            continue;
          }

          // Consulta bem-sucedida: marca como verificada nesta sessao e limpa erro anterior
          _boletosConsultadosSessao.add(nn);
          p.ultimaConsultaApi = agoraStr;
          p.erroUltimaConsulta = '';
          p.situacaoBancaria = (resLiq['situacao'] ?? 'EM_ABERTO').toString();

          if (resLiq['pago'] == true) {
            p.paga = true;
            final dtPag = (resLiq['dataPagamento'] ?? '').toString().trim();
            p.dataBaixa = dtPag.isNotEmpty ? dtPag : DateFormat('dd/MM/yyyy').format(DateTime.now());
            p.obsBaixa = 'Baixa Automática Confirmada API Sicredi (${p.situacaoBancaria})';
            p.registrarEvento('Pagamento confirmado pela API Sicredi em ${p.dataBaixa} (${moeda.format(p.valor)})');
            algumaBaixada = true;
            houveAlteracao = true;

            final chaveBaixa = 'bol_pago_$nn';
            if (!p.alertasEmitidos.contains(chaveBaixa)) {
              p.alertasEmitidos.add(chaveBaixa);
              _registrarAlertaCobrancaCentral(
                chaveUnica: chaveBaixa,
                numeroOS: numOS,
                cliente: cliNome,
                parcela: p,
                tituloEvento: 'Baixa Confirmada (Pago)',
                detalhe: 'Pagamento confirmado pelo Sicredi em ${p.dataBaixa}. Alertas de cobrança encerrados.',
              );
              try {
                await ServicoNotificacaoOneSignal.enviarPush(
                  destinatarioLogin: 'todos',
                  titulo: '💰 Boleto Pago • $cliNome',
                  mensagem: '${p.identificadorExibicao} (${moeda.format(p.valor)} • Venc ${p.vencimento}) confirmado pela API Sicredi (${p.rotuloOrigem}). Baixa automática realizada!',
                  dados: {'tipo': 'cobranca_baixa', 'nosso_numero': nn},
                );
              } catch (_) {}
            }
          }
        }

        if (houveAlteracao) {
          final String novoStatus = pl.todasPagas
              ? (pl.tipoDoc == 'Nota Fiscal' ? 'Faturado (NF)' : 'Faturado (Recibo)')
              : (pl.formaPagamento == 'À Vista' ? 'A Receber (À Vista)' : 'A Receber (${pl.pagasCount}/${pl.totalParcelas})');
          final novaDesc = CobrancaHelper.injetarPlano((s['descricao'] ?? '').toString(), pl);
          s['descricao'] = novaDesc;
          s['status'] = novoStatus;

          await _salvarOuAtualizarServicoDeOS(
            servico: s,
            novaDescricao: novaDesc,
            totalAtualizado: pl.valorTotal,
            novoStatusServico: novoStatus,
            novoStatusOS: CicloOSStatus.faturada,
          );

          if (algumaBaixada && mounted) {
            setState(() {});
            _carregarOfflineEOrcamentos();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                backgroundColor: corVerdeWhats,
                content: Text('🏦 Baixa Automática Sicredi: pagamento de $cliNome confirmado pelo banco!'),
              ),
            );
          }
        }
      }
    } catch (_) {
    } finally {
      _verificandoBaixasSicredi = false;
    }
  }

    void _modalDetalhesServicoCompleto(Map<String, dynamic> s) {
    final num qtd = s['quantidade'] is num ? s['quantidade'] : 1;
    final num unit = s['valor_unitario'] is num ? s['valor_unitario'] : 0;
    final double total = (qtd * unit).toDouble();
    final fmtMoeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    final numOS = _extrairNumeroOS(s);
    final String stAtual = (s['status'] ?? 'Pendente').toString().trim();
    final bool fat = stAtual == 'Faturado' || stAtual == 'Quitado' || stAtual.startsWith('Faturado');
    final bool emReceber = stAtual.startsWith('A Receber');
    final String descBruta = (s['descricao'] ?? '').toString();
    final plano = CobrancaHelper.extrairPlano(descBruta);
    final List<ItemServico> itensDetalhados = _converterDescricaoEmItens(descBruta, total);

    Color corSt = Colors.amberAccent;
    if (emReceber) corSt = Colors.orangeAccent;
    if (fat) corSt = corVerdeWhats;

    showDialog(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        child: Scaffold(
          backgroundColor: corFundoApp,
          appBar: AppBar(
            backgroundColor: corCardFundo,
            elevation: 2,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new, color: corCianoEletrico, size: 18),
              tooltip: 'Voltar',
              onPressed: () => Navigator.pop(ctx),
            ),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  numOS.isNotEmpty ? 'Detalhes • O.S. #$numOS' : 'Detalhes do Faturamento',
                  style: const TextStyle(color: corCianoEletrico, fontSize: 15.5, fontWeight: FontWeight.bold),
                ),
                Text(
                  (s['cliente'] ?? 'Cliente').toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.grey, fontSize: 11),
                ),
              ],
            ),
            actions: [
              Center(
                child: Container(
                  margin: const EdgeInsets.only(right: 12),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: corSt.withOpacity(0.18),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: corSt.withOpacity(0.6)),
                  ),
                  child: Text(stAtual.toUpperCase(), style: TextStyle(color: corSt, fontSize: 10, fontWeight: FontWeight.bold)),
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
                  // BLOCO 1: DADOS DO CLIENTE E ATENDIMENTO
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
                        const Text('1. DADOS DO CLIENTE / ATENDIMENTO', style: TextStyle(color: corCianoEletrico, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.6)),
                        const SizedBox(height: 8),
                        Text((s['cliente'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5, color: corTextoClaro)),
                        const SizedBox(height: 4),
                        Builder(builder: (_) {
                          final docDet = _obterCpfCnpjServico(s, plano);
                          return Text(
                            '📄 CPF/CNPJ: ${docDet.isNotEmpty ? docDet : 'Não cadastrado'}',
                            style: TextStyle(
                              fontSize: 12,
                              color: docDet.isNotEmpty ? corTextoClaro : Colors.amberAccent,
                              fontWeight: FontWeight.w600,
                            ),
                          );
                        }),
                        if (s['telefone'] != null && s['telefone'].toString().isNotEmpty)
                          Text('📞 Telefone: ${s['telefone']}', style: const TextStyle(fontSize: 12, color: corCianoSuave)),
                        if (s['endereco'] != null && s['endereco'].toString().isNotEmpty)
                          Text('📍 Endereço: ${s['endereco']}', style: const TextStyle(fontSize: 12, color: Colors.grey)),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('👤 Técnico: ${s['tecnico'] ?? 'Escritório'}', style: const TextStyle(fontSize: 11.5, color: corCianoSuave, fontWeight: FontWeight.bold)),
                            Text('📅 Data: ${s['data'] ?? '-'}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // BLOCO 2: ITENS, PECAS E SERVICOS DISCRIMINADOS
                  const Text('2. PEÇAS E SERVIÇOS DISCRIMINADOS', style: TextStyle(color: corCianoEletrico, fontSize: 11.5, fontWeight: FontWeight.bold, letterSpacing: 0.6)),
                  const SizedBox(height: 8),
                  if (itensDetalhados.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: corCardFundo, borderRadius: BorderRadius.circular(10)),
                      child: const Text('Nenhum item discriminado.', style: TextStyle(color: Colors.grey, fontSize: 12.5)),
                    )
                  else
                    ...itensDetalhados.asMap().entries.map((entry) {
                      final idxItem = entry.key + 1;
                      final it = entry.value;
                      final qStr = (it.quantidade % 1 == 0) ? it.quantidade.toInt().toString() : it.quantidade.toString();
                      return Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 7),
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: corCardFundo,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.white12),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CircleAvatar(
                              radius: 12,
                              backgroundColor: const Color(0xFF0F354A),
                              child: Text('$idxItem', style: const TextStyle(color: corCianoEletrico, fontSize: 11, fontWeight: FontWeight.bold)),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(it.descricao, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corTextoClaro)),
                                  const SizedBox(height: 3),
                                  Text(
                                    podeVerValores
                                        ? 'Qtd: ${qStr}x  •  Unit: ${fmtMoeda.format(it.valorUnitario)}'
                                        : 'Qtd: ${qStr}x  •  Valor protegido',
                                    style: const TextStyle(fontSize: 11.5, color: corCianoSuave),
                                  ),
                                ],
                              ),
                            ),
                            Text(
                              podeVerValores ? fmtMoeda.format(it.subtotal) : 'R\$ ***',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.amberAccent),
                            ),
                          ],
                        ),
                      );
                    }),

                  // BLOCO 3: DADOS FISCAIS E PARCELAMENTO
                  if (plano != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: corCardFundo,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.amberAccent.withOpacity(0.45)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('3. DADOS FISCAIS & COBRANÇA', style: TextStyle(color: Colors.amberAccent, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.6)),
                          const SizedBox(height: 6),
                          Text(
                            '🧾 ${plano.tipoDoc}${plano.numeroNota.isNotEmpty ? ' Nº ${plano.numeroNota}' : ''}  •  ${plano.formaPagamento}',
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: corTextoClaro),
                          ),
                          if (plano.parcelas.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            ...plano.parcelas.asMap().entries.map((entry) {
                              final idxP = entry.key;
                              final p = entry.value;
                              final vencida = CobrancaHelper.isVencidaD1(p);
                              return Container(
                                margin: const EdgeInsets.only(bottom: 5),
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                decoration: BoxDecoration(
                                  color: p.paga ? corVerdeWhats.withOpacity(0.12) : (vencida ? Colors.redAccent.withOpacity(0.15) : const Color(0xFF0E1826)),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: p.paga ? corVerdeWhats.withOpacity(0.4) : (vencida ? Colors.redAccent : Colors.white12)),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Parcela ${p.numero}/${plano.totalParcelas} • ${podeVerValores ? fmtMoeda.format(p.valor) : 'R\$ ***'}',
                                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: p.paga ? corVerdeWhats : (vencida ? Colors.redAccent : corTextoClaro)),
                                          ),
                                          Text(
                                            p.paga
                                                ? '✅ Paga em ${p.dataBaixa}${p.obsBaixa.isNotEmpty ? ' (${p.obsBaixa})' : ''}'
                                                : (vencida ? '🚨 Venceu ${p.vencimento} (D+${CobrancaHelper.diasAtraso(p)})' : '📆 Vence em ${p.vencimento}'),
                                            style: TextStyle(fontSize: 11, color: p.paga ? corVerdeWhats : (vencida ? Colors.redAccent : Colors.grey)),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (!p.paga)
                                      ElevatedButton(
                                        style: ElevatedButton.styleFrom(backgroundColor: vencida ? Colors.redAccent : corVerdeWhats, foregroundColor: Colors.white, visualDensity: VisualDensity.compact),
                                        onPressed: () {
                                          Navigator.pop(ctx);
                                          _modalBaixarParcela(s, plano, idxP);
                                        },
                                        child: const Text('Baixar', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                      )
                                    else
                                      TextButton(
                                        style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                                        onPressed: () {
                                          Navigator.pop(ctx);
                                          _estornarParcela(s, plano, idxP);
                                        },
                                        child: const Text('Estornar', style: TextStyle(fontSize: 10.5, color: Colors.amberAccent)),
                                      ),
                                  ],
                                ),
                              );
                            }),
                          ],
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 14),
                  // BLOCO 4: TOTAL GERAL DESTACADO
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF142030),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: corVerdeWhats.withOpacity(0.65), width: 1.4),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('TOTAL DO FATURAMENTO:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.white)),
                        Text(
                          podeVerValores ? fmtMoeda.format(total) : 'R\$ ***',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: corVerdeWhats),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),
                  // ACOES DO RODAPE
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (!fat && !emReceber && podeVerValores)
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(backgroundColor: Colors.amberAccent, foregroundColor: Colors.black),
                          icon: const Icon(Icons.attach_money, size: 17),
                          label: const Text('Editar Itens e Valores', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _modalGerenciarItensDoServico(s);
                          },
                        ),
                      if (!fat && !emReceber)
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(backgroundColor: Colors.orangeAccent, foregroundColor: Colors.black),
                          icon: const Icon(Icons.alt_route_rounded, size: 16),
                          label: const Text('Enviar p/ Gerir Ciclo', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _modalEnviarParaGerirCiclo(s);
                          },
                        ),
                      if (plano != null && (plano.notaPdfUrl.isNotEmpty || plano.notaXmlUrl.isNotEmpty || plano.parcelas.any((p) => p.linhaDigitavel.trim().isNotEmpty)))
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white),
                          icon: const Icon(Icons.cloud_download_rounded, size: 16),
                          label: Text(
                            (plano.notaPdfUrl.isNotEmpty || plano.notaXmlUrl.isNotEmpty) && plano.parcelas.any((p) => p.linhaDigitavel.trim().isNotEmpty)
                                ? 'NF-e + Boleto / Enviar'
                                : ((plano.notaPdfUrl.isNotEmpty || plano.notaXmlUrl.isNotEmpty) ? 'DANFSe / XML / Enviar' : 'Boleto / Enviar'),
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _abrirCentralEnvioDownloadNFSe(
                              servico: s,
                              numeroNota: plano.numeroNota,
                              pdfUrl: plano.notaPdfUrl,
                              xmlUrl: plano.notaXmlUrl,
                              plano: plano,
                            );
                          },
                        ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(side: const BorderSide(color: corCianoEletrico), foregroundColor: corCianoEletrico),
                        icon: const Icon(Icons.receipt_long, size: 16),
                        label: const Text('Emitir Recibo', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                        onPressed: () {
                          Navigator.pop(ctx);
                          _gerarDocDiretoDoServico(s, 'RECIBO');
                        },
                      ),
                      ...(() {
                        final bool temNfDet = plano != null && (plano.numeroNota.trim().isNotEmpty || plano.notaIdApi.trim().isNotEmpty);
                        final bool temBolDet = plano != null && plano.parcelas.any((p) => p.linhaDigitavel.trim().isNotEmpty || p.nossoNumero.trim().isNotEmpty);
                        final bool faltaBoletoDet = plano != null && plano.formaPagamento == 'Boleto Parcelado' && !temBolDet;
                        return <Widget>[
                          if (faltaBoletoDet || (temNfDet && !temBolDet && !fat))
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(backgroundColor: Colors.orangeAccent, foregroundColor: Colors.black),
                              icon: const Icon(Icons.account_balance_rounded, size: 16),
                              label: Text(
                                temNfDet ? 'Emitir Boleto Sicredi (NF Nº ${plano!.numeroNota} já emitida)' : 'Emitir Boleto Sicredi',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                              ),
                              onPressed: () {
                                Navigator.pop(ctx);
                                _modalFaturarComCobranca(s);
                              },
                            ),
                          if (emReceber)
                            OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.amberAccent), foregroundColor: Colors.amberAccent),
                              icon: const Icon(Icons.undo, size: 16),
                              label: const Text('Reverter para A Faturar', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                              onPressed: () {
                                Navigator.pop(ctx);
                                _reverterReceberParaAFaturar(s);
                              },
                            ),
                          if (!emReceber && (fat || (!temNfDet && !temBolDet)))
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(backgroundColor: fat ? Colors.amberAccent : corVerdeWhats, foregroundColor: fat ? Colors.black : Colors.white),
                              icon: Icon(fat ? Icons.undo : Icons.check_circle, size: 16),
                              label: Text(fat ? 'Reverter para A Faturar' : 'Faturar Agora', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                              onPressed: () {
                                Navigator.pop(ctx);
                                _alternarStatusFaturado(s);
                              },
                            ),
                        ];
                      }()),
                    ],
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<ItemServico> _converterDescricaoEmItens(String descricao, num valorTotal) {
    String dLimpa = CobrancaHelper.descricaoLimpa(descricao);
    if (dLimpa.trim().isEmpty) {
      if (valorTotal > 0) {
        return [ItemServico(descricao: 'Serviço / Atendimento Técnico', quantidade: 1, valorUnitario: valorTotal.toDouble())];
      }
      return [];
    }

    // Limpa O.S. tag e observações de torre/oficina
    dLimpa = dLimpa
        .replaceAll(RegExp(r'\[?(?:OS|O\.S\.)[-\s#]*\d+[^\]]*\]?[-:\s]*', caseSensitive: false), '')
        .replaceAll(RegExp(r'\[(?:Obs\.?\s*Torre|TORRE|ADMIN|DEVOLVIDO|MOTIVO|RETORNO|PENDÊNCIA|AGUARDANDO|OBSERVAÇÃO|MSG|MENSAGEM|RUA EXECUTADO|OFICINA|BANCADA|EXECUÇÃO|EXECUTADO|ORÇAMENTO|SOLICITADO|SERVIÇO|TÉCNICO|LAUDO)[^\]]*\][:\s-]*', caseSensitive: false), ' §§ITEM§§ ');

    dLimpa = dLimpa.replaceAll(RegExp(r'(?:\r?\n\s*•|\s*•\s*|\s*\|\s*)'), ' §§ITEM§§ ');
    dLimpa = dLimpa.replaceAll(RegExp(r'(?:\r?\n)(?=\s*\d+(?:[.,]\d+)?\s*[xX]\b)'), ' §§ITEM§§ ');

    final partes = dLimpa.split('§§ITEM§§');
    final List<ItemServico> resultado = [];

    for (var p in partes) {
      final itemStr = p.replaceAll(RegExp(r'[\r\n]+'), ' ').replaceAll(RegExp(r'\s{2,}'), ' ').trim();
      if (itemStr.isEmpty) continue;
      if (RegExp(r'^(?:obs\.?\s*torre|mensagem\s*da\s*torre|motivo\s*da?\s*devolu)', caseSensitive: false).hasMatch(itemStr)) continue;

      final regexCompleto = RegExp(r'^(?:(\d+(?:[\.,]\d+)?)\s*x\s*)?(.*?)\s*(?:\(\s*R\$\s*([\d\.,]+)\s*\)|[-–—:=]\s*R\$\s*([\d\.,]+))\s*$', caseSensitive: false);
      final matchCompleto = regexCompleto.firstMatch(itemStr);
      if (matchCompleto != null) {
        final q = double.tryParse((matchCompleto.group(1) ?? '1').replaceAll(',', '.')) ?? 1;
        final d = (matchCompleto.group(2) ?? '').trim();
        String vRaw = (matchCompleto.group(3) ?? matchCompleto.group(4) ?? '0').trim();
        if (vRaw.contains(',') && vRaw.contains('.')) {
          vRaw = vRaw.replaceAll('.', '').replaceAll(',', '.');
        } else {
          vRaw = vRaw.replaceAll(',', '.');
        }
        final v = double.tryParse(vRaw) ?? 0.0;
        resultado.add(ItemServico(descricao: d.isNotEmpty ? d : itemStr, quantidade: q, valorUnitario: v));
        continue;
      }

      final regexSimples = RegExp(r'^(\d+(?:[\.,]\d+)?)\s*x\s*(.*)$', caseSensitive: false);
      final matchSimples = regexSimples.firstMatch(itemStr);
      if (matchSimples != null) {
        final q = double.tryParse(matchSimples.group(1)!.replaceAll(',', '.')) ?? 1;
        final d = (matchSimples.group(2) ?? '').trim();
        resultado.add(ItemServico(descricao: d, quantidade: q, valorUnitario: 0.0));
        continue;
      }

      resultado.add(ItemServico(descricao: itemStr, quantidade: 1, valorUnitario: 0.0));
    }

    final double somaParsed = resultado.fold(0.0, (acc, it) => acc + it.subtotal);
    if (valorTotal > 0 && somaParsed <= 0.001) {
      if (resultado.isNotEmpty) {
        final qPrimeiro = resultado.first.quantidade > 0 ? resultado.first.quantidade : 1.0;
        resultado.first.valorUnitario = double.parse((valorTotal.toDouble() / qPrimeiro).toStringAsFixed(2));
      } else {
        resultado.add(ItemServico(descricao: dLimpa.trim(), quantidade: 1, valorUnitario: valorTotal.toDouble()));
      }
    }

    return resultado;
  }

  String _formatarItensEmDescricao(List<ItemServico> itens) {
    return itens.map((e) {
      final qStr = (e.quantidade % 1 == 0) ? e.quantidade.toInt().toString() : e.quantidade.toString();
      return "${qStr}x ${e.descricao} (R\$ ${e.valorUnitario.toStringAsFixed(2)})";
    }).join(' | ');
  }

  void _modalItemDialog({
    required BuildContext parentCtx,
    ItemServico? itemEdit,
    required void Function(ItemServico itemSalvo) onSalvar,
  }) {
    final dC = TextEditingController(text: itemEdit?.descricao ?? '');
    final qC = TextEditingController(text: itemEdit != null ? (itemEdit.quantidade % 1 == 0 ? itemEdit.quantidade.toInt().toString() : itemEdit.quantidade.toString()) : '1');
    final vC = TextEditingController(text: itemEdit != null ? itemEdit.valorUnitario.toStringAsFixed(2) : '');

    showDialog(
      context: parentCtx,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corCianoEletrico)),
        title: Text(itemEdit != null ? '✏️ Editar Item e Preço' : '➕ Adicionar Item e Preço', style: const TextStyle(color: corCianoEletrico, fontSize: 16)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: dC,
                minLines: 3,
                maxLines: 5,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Descrição / Peça / Serviço', alignLabelWithHint: true),
              ),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: TextField(controller: qC, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Qtd', isDense: true))),
                const SizedBox(width: 8),
                Expanded(child: TextField(controller: vC, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Valor Unit. (R\$)', isDense: true))),
              ]),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6)),
            child: const Text('Salvar'),
            onPressed: () {
              if (dC.text.trim().isEmpty) return;
              final q = double.tryParse(qC.text.replaceAll(',', '.')) ?? 1;
              final v = double.tryParse(vC.text.replaceAll(',', '.')) ?? 0;
              onSalvar(ItemServico(descricao: dC.text.trim(), quantidade: q, valorUnitario: v));
              Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
  }

  void _modalEnviarParaGerirCiclo(Map<String, dynamic> servico) {
    final numOS = _extrairNumeroOS(servico);
    final motivoC = TextEditingController();
    bool enviando = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Colors.orangeAccent),
          ),
          title: const Row(
            children: [
              Icon(Icons.alt_route_rounded, color: Colors.orangeAccent, size: 22),
              SizedBox(width: 8),
              Expanded(child: Text('Enviar para Gerir Ciclo de O.S.', style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: corTextoClaro))),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("Cliente: ${servico['cliente'] ?? ''}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: corCianoSuave)),
                if (numOS.isNotEmpty) Text("Ref. O.S.: #$numOS", style: const TextStyle(fontSize: 11, color: Colors.amberAccent, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                const Text(
                  'Este item será removido do Faturamento (sem duplicar) e enviado para Gerir Ciclo de O.S. para decisão da próxima etapa.',
                  style: TextStyle(fontSize: 11, color: Colors.grey),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: motivoC,
                  minLines: 3,
                  maxLines: 5,
                  decoration: const InputDecoration(
                    labelText: 'Motivo da Devolução *',
                    hintText: 'Ex: Ajustar orçamento, retorno/garantia, enviar para bancada...',
                    alignLabelWithHint: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.orangeAccent, foregroundColor: Colors.black),
              onPressed: enviando
                  ? null
                  : () async {
                      final motivo = motivoC.text.trim();
                      if (motivo.isEmpty) {
                        ScaffoldMessenger.of(ctx).showSnackBar(const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Informe o motivo da devolução!')));
                        return;
                      }
                      setD(() => enviando = true);
                      try {
                        final descLimpa = CobrancaHelper.descricaoLimpa((servico['descricao'] ?? '').toString());
                        final dynamic idOSOrigem = servico['id_os_origem'];
                        if (idOSOrigem != null || numOS.isNotEmpty) {
                          final numLimpo = numOS.replaceAll(RegExp(r'[^\d]'), '');
                          dynamic idAlvo = idOSOrigem;
                          if (idAlvo == null && numLimpo.isNotEmpty) {
                            final busca = await supabase.from('ordens_servico').select('id').ilike('numero_os', '%$numLimpo%').limit(1);
                            if (busca.isNotEmpty) idAlvo = busca.first['id'];
                          }

                          if (idAlvo != null) {
                            await ServicoOS.atualizarCicloOS(
                              id: idAlvo,
                              numeroOS: numOS,
                              novoStatus: CicloOSStatus.aguardandoEscritorio,
                              observacaoTecnico: "[DEVOLVIDO DO FATURAMENTO]: $motivo",
                              visualizadoPeloTecnico: false,
                            );
                          } else {
                            await supabase.from('ordens_servico').insert({
                              'numero_os': numOS.isNotEmpty ? numOS : "OS-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}",
                              'cliente': servico['cliente'] ?? '',
                              'telefone': servico['telefone'] ?? '',
                              'endereco': servico['endereco'] ?? '',
                              'descricao_problema': descLimpa,
                              'tecnico_designado': servico['tecnico'] ?? 'escritorio',
                              'prioridade': 'Normal',
                              'status': CicloOSStatus.aguardandoEscritorio,
                              'data_abertura': DateFormat('dd/MM/yyyy • HH:mm').format(DateTime.now()),
                              'observacao_tecnico': "[DEVOLVIDO DO FATURAMENTO]: $motivo",
                              'visualizado_pelo_tecnico': false,
                            });
                          }
                        } else {
                          final novoNum = "OS-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}";
                          await supabase.from('ordens_servico').insert({
                            'numero_os': novoNum,
                            'cliente': servico['cliente'] ?? '',
                            'telefone': servico['telefone'] ?? '',
                            'endereco': servico['endereco'] ?? '',
                            'descricao_problema': descLimpa,
                            'tecnico_designado': servico['tecnico'] ?? 'escritorio',
                            'prioridade': 'Normal',
                            'status': CicloOSStatus.aguardandoEscritorio,
                            'data_abertura': DateFormat('dd/MM/yyyy • HH:mm').format(DateTime.now()),
                            'observacao_tecnico': "[DEVOLVIDO DO FATURAMENTO]: $motivo",
                            'visualizado_pelo_tecnico': false,
                          });
                        }

                        if (servico['id'] != null && !servico['id'].toString().startsWith('os_')) {
                          await supabase.from('servicos').delete().eq('id', servico['id']);
                        }
                        if (numOS.isNotEmpty) {
                          try {
                            final relacionados = await supabase.from('servicos').select('id, status').ilike('descricao', '%$numOS%');
                            for (final r in relacionados) {
                              final stR = (r['status'] ?? '').toString().toLowerCase();
                              if (!stR.contains('faturad') && !stR.contains('quitad')) {
                                await supabase.from('servicos').delete().eq('id', r['id']);
                              }
                            }
                          } catch (_) {}
                        }

                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(backgroundColor: Colors.orange.shade800, content: const Text('↩️ Item removido do Faturamento e enviado para Gerir Ciclo de O.S.!')),
                          );
                        }
                      } catch (e) {
                        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro: $e')));
                      } finally {
                        if (ctx.mounted) setD(() => enviando = false);
                      }
                    },
              child: const Text('Enviar para Gerir Ciclo de O.S.', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _salvarOuAtualizarServicoDeOS({
    required Map<String, dynamic> servico,
    required String novaDescricao,
    required double totalAtualizado,
    required String novoStatusServico,
    required String novoStatusOS,
    String? telefoneNovo,
  }) async {
    final numOS = _extrairNumeroOS(servico);
    final isOS = servico['id'].toString().startsWith('os_');

    final payloadSrv = {
      'cliente': servico['cliente'],
      'telefone': telefoneNovo ?? (servico['telefone'] ?? ''),
      'endereco': servico['endereco'] ?? '',
      'descricao': novaDescricao.isNotEmpty ? novaDescricao : servico['descricao'],
      'quantidade': 1,
      'valor_unitario': totalAtualizado,
      'status': novoStatusServico,
      'tecnico': servico['tecnico'] ?? 'Equipe Técnica',
      'data': DateFormat('dd/MM/yyyy').format(DateTime.now()),
    };

    if (isOS) {
      try {
        dynamic idExistente;
        if (numOS.isNotEmpty) {
          final busca = await supabase.from('servicos').select('id, status').ilike('descricao', '%$numOS%').limit(1).timeout(const Duration(seconds: 6));
          if (busca.isNotEmpty) idExistente = busca.first['id'];
        }
        if (idExistente != null) {
          await supabase.from('servicos').update(payloadSrv).eq('id', idExistente).timeout(const Duration(seconds: 6));
        } else {
          await supabase.from('servicos').insert(payloadSrv).timeout(const Duration(seconds: 6));
        }
      } catch (_) {
        await ServicoLicencaBugs.aplicarUpdateLocalEEnfileirarServico(
          id: servico['id'],
          numeroOS: numOS,
          dados: payloadSrv,
          ehInsert: true,
        );
      }

      await ServicoOS.atualizarCicloOS(
        id: servico['id_os_origem'] ?? servico['id'].toString().replaceFirst('os_', ''),
        numeroOS: numOS,
        novoStatus: novoStatusOS,
        cliente: (servico['cliente'] ?? '').toString(),
        telefone: telefoneNovo ?? (servico['telefone'] ?? '').toString(),
        endereco: (servico['endereco'] ?? '').toString(),
        visualizadoPeloTecnico: true,
      );
    } else {
      try {
        await supabase.from('servicos').update(payloadSrv).eq('id', servico['id']).timeout(const Duration(seconds: 6));
      } catch (_) {
        await ServicoLicencaBugs.aplicarUpdateLocalEEnfileirarServico(
          id: servico['id'],
          numeroOS: numOS,
          dados: payloadSrv,
          ehInsert: false,
        );
      }

      if (numOS.isNotEmpty) {
        final numLimpo = numOS.replaceAll(RegExp(r'[^\d]'), '');
        if (numLimpo.isNotEmpty) {
          try {
            await supabase.from('ordens_servico').update({
              'cliente': servico['cliente'],
              'telefone': telefoneNovo ?? (servico['telefone'] ?? ''),
              'endereco': servico['endereco'] ?? '',
              'status': novoStatusOS,
              'visualizado_pelo_tecnico': true,
            }).ilike('numero_os', '%$numLimpo%');
          } catch (_) {}
        }
      }
    }
  }
  void _modalGerenciarItensDoServico(Map<String, dynamic> servico) {
    final descBruta = servico['descricao']?.toString() ?? '';
    final planoExistente = CobrancaHelper.extrairPlano(descBruta);
    final num qtdOrig = servico['quantidade'] is num ? servico['quantidade'] : 1;
    final num unitOrig = servico['valor_unitario'] is num ? servico['valor_unitario'] : 0;
    final double valorTotalOriginal = (qtdOrig * unitOrig).toDouble();
    final String numOSOriginal = _extrairNumeroOS(servico);
    final List<ItemServico> itens = _converterDescricaoEmItens(descBruta, valorTotalOriginal);
    final String statusAtualBruto = (servico['status'] ?? 'Emitir NF').toString().trim();
    final bool estavaEmReceber = statusAtualBruto.startsWith('A Receber');
    String situacaoFaturamento = statusAtualBruto;
    final cliCad = _buscarClienteDoServico(servico);
    final cliNomeC = TextEditingController(text: cliCad != null ? cliCad.nome : (servico['cliente'] ?? '').toString());
    final cliDocC = TextEditingController(text: _obterCpfCnpjServico(servico, planoExistente));
    final cliFoneC = TextEditingController(text: (servico['telefone'] ?? '').toString().trim().isNotEmpty ? servico['telefone'].toString() : (cliCad?.telefone ?? ''));
    final cliEmailC = TextEditingController(text: (planoExistente?.emailCliente ?? '').trim().isNotEmpty ? planoExistente!.emailCliente : (cliCad?.email ?? ''));
    final cliEndC = TextEditingController(text: (cliCad != null && cliCad.endereco.trim().isNotEmpty) ? cliCad.endereco : (servico['endereco'] ?? '').toString());
    final cliBairroC = TextEditingController(text: cliCad?.bairro ?? '');
    final cliCidadeC = TextEditingController(text: cliCad?.cidade ?? '');
    bool atualizarCadastroCliente = true;
    String? idClienteVinculado = cliCad?.id;
    if (!estavaEmReceber &&
        situacaoFaturamento != 'Emitir NF' &&
        situacaoFaturamento != 'Emitir Recibo' &&
        situacaoFaturamento != 'Aguardando Parcela' &&
        !situacaoFaturamento.startsWith('Faturado')) {
      situacaoFaturamento = 'Emitir NF';
    }
    bool salvando = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) {
          final double totalAtualizado = itens.fold(0.0, (acc, it) => acc + it.subtotal);

          return Dialog.fullscreen(
            child: Scaffold(
              backgroundColor: corFundoApp,
              appBar: AppBar(
                backgroundColor: corCardFundo,
                elevation: 2,
                leading: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white70),
                  tooltip: 'Cancelar e Voltar',
                  onPressed: () => Navigator.pop(ctx),
                ),
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Editar Faturamento', style: TextStyle(color: corCianoEletrico, fontSize: 16, fontWeight: FontWeight.bold)),
                    Text('Cliente: ${servico['cliente'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.grey, fontSize: 11)),
                  ],
                ),
                actions: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: corVerdeWhats,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: salvando
                          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                          : const Icon(Icons.check_rounded, size: 18),
                      label: const Text('Salvar', style: TextStyle(fontWeight: FontWeight.bold)),
                      onPressed: salvando
                          ? null
                          : () async {
                              setM(() => salvando = true);
                              var novaDescricao = _formatarItensEmDescricao(itens);
                              if (numOSOriginal.isNotEmpty && !novaDescricao.contains(numOSOriginal)) { novaDescricao = '[OS #$numOSOriginal] $novaDescricao'; }
                              final nomeCliNovo = cliNomeC.text.trim().isNotEmpty ? cliNomeC.text.trim() : (servico['cliente'] ?? '').toString();
                              final docCliNovo = cliDocC.text.trim();
                              final foneCliNovo = cliFoneC.text.trim();
                              final emailCliNovo = cliEmailC.text.trim();
                              final endMontado = [
                                cliEndC.text.trim(),
                                cliBairroC.text.trim(),
                                cliCidadeC.text.trim(),
                              ].where((p) => p.isNotEmpty).join(', ');

                              if (planoExistente != null) {
                                if ((planoExistente.valorTotal - totalAtualizado).abs() > 0.01 && totalAtualizado > 0) {
                                  planoExistente.valorTotal = totalAtualizado;
                                }
                                if (docCliNovo.isNotEmpty) planoExistente.cpfCnpj = docCliNovo;
                                if (emailCliNovo.isNotEmpty) planoExistente.emailCliente = emailCliNovo;
                                novaDescricao = CobrancaHelper.injetarPlano(novaDescricao, planoExistente);
                              }
                              final bool ehFaturado = situacaoFaturamento.startsWith('Faturado');
                              final bool manterFaturada = ehFaturado || situacaoFaturamento.startsWith('A Receber');
                              final Map<String, dynamic> servicoAtualizadoMap = {
                                ...servico,
                                'cliente': nomeCliNovo,
                                'telefone': foneCliNovo,
                                'endereco': endMontado.isNotEmpty ? endMontado : (servico['endereco'] ?? ''),
                                'cpf_cnpj': docCliNovo,
                                'email': emailCliNovo,
                              };
                              try {
                                await _salvarOuAtualizarServicoDeOS(
                                  servico: servicoAtualizadoMap,
                                  novaDescricao: novaDescricao,
                                  totalAtualizado: totalAtualizado,
                                  novoStatusServico: situacaoFaturamento,
                                  novoStatusOS: manterFaturada ? CicloOSStatus.faturada : CicloOSStatus.aguardandoFaturamento,
                                  telefoneNovo: foneCliNovo,
                                );

                                if (atualizarCadastroCliente && nomeCliNovo.isNotEmpty) {
                                  try {
                                    final locaisCli = await CacheOffline.carregarClientesLocal();
                                    final cliExist = locaisCli.where((c) =>
                                        (idClienteVinculado != null && c.id == idClienteVinculado) ||
                                        c.nome.trim().toLowerCase() == nomeCliNovo.toLowerCase()).firstOrNull;
                                    final novoCli = DadosCliente(
                                      id: cliExist?.id ?? idClienteVinculado ?? DateTime.now().millisecondsSinceEpoch.toString(),
                                      nome: nomeCliNovo,
                                      responsavel: cliExist?.responsavel ?? '',
                                      telefone: foneCliNovo,
                                      documento: docCliNovo,
                                      email: emailCliNovo,
                                      endereco: cliEndC.text.trim(),
                                      bairro: cliBairroC.text.trim(),
                                      cidade: cliCidadeC.text.trim(),
                                      complemento: cliExist?.complementoLimpo ?? '',
                                      zelador: cliExist?.zelador ?? '',
                                      zeladorWhatsapp: cliExist?.zeladorWhatsapp ?? '',
                                      administradora: cliExist?.administradora ?? '',
                                    );
                                    locaisCli.removeWhere((c) => c.id == novoCli.id || c.nome.trim().toLowerCase() == nomeCliNovo.toLowerCase());
                                    locaisCli.add(novoCli);
                                    locaisCli.sort((a, b) => a.nome.trim().toLowerCase().compareTo(b.nome.trim().toLowerCase()));
                                    await CacheOffline.salvarClientesLocal(locaisCli);
                                    final payloadCli = {
                                      'nome': novoCli.nome,
                                      'telefone': novoCli.telefone,
                                      'cpf_cnpj': novoCli.documento,
                                      'email': novoCli.email,
                                      'endereco': novoCli.endereco,
                                      'bairro': novoCli.bairro,
                                      'cidade': novoCli.cidade,
                                    };
                                    if (cliExist?.id != null && !cliExist!.id!.startsWith('17')) {
                                      await supabase.from('clientes').update(payloadCli).eq('id', cliExist.id!).timeout(const Duration(seconds: 6));
                                    } else {
                                      final buscaC = await supabase.from('clientes').select('id').ilike('nome', nomeCliNovo).maybeSingle().timeout(const Duration(seconds: 6));
                                      if (buscaC != null && buscaC['id'] != null) {
                                        await supabase.from('clientes').update(payloadCli).eq('id', buscaC['id']).timeout(const Duration(seconds: 6));
                                      } else {
                                        await supabase.from('clientes').insert(payloadCli).timeout(const Duration(seconds: 6));
                                      }
                                    }
                                    await _carregarOfflineEOrcamentos();
                                  } catch (_) {}
                                }

                                if (ctx.mounted) Navigator.pop(ctx);
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(backgroundColor: Colors.green, content: Text('✅ Faturamento salvo com sucesso!')),
                                  );
                                }
                              } catch (e) {
                                if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro ao salvar: $e')));
                              } finally {
                                if (ctx.mounted) setM(() => salvando = false);
                              }
                            },
                    ),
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
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: corCardFundo,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: corCianoEletrico.withOpacity(0.5)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('SITUAÇÃO / AÇÃO DO FATURAMENTO:', style: TextStyle(color: corCianoEletrico, fontSize: 12, fontWeight: FontWeight.bold, letterSpacing: 0.8)),
                            const SizedBox(height: 10),
                            DropdownButtonFormField<String>(
                              value: situacaoFaturamento,
                              dropdownColor: const Color(0xFF142030),
                              decoration: const InputDecoration(
                                labelText: 'Selecione a ação desejada',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: [
                                if (estavaEmReceber)
                                  DropdownMenuItem(value: statusAtualBruto, child: Text('📆 Manter em A Receber ($statusAtualBruto)', style: const TextStyle(color: Colors.orangeAccent, fontSize: 13, fontWeight: FontWeight.bold))),
                                const DropdownMenuItem(value: 'Emitir NF', child: Text('📄 Emitir NF (Nota Fiscal)', style: TextStyle(color: Colors.amberAccent, fontSize: 13, fontWeight: FontWeight.bold))),
                                DropdownMenuItem(value: 'Emitir Recibo', child: Text('🧾 Emitir Recibo de Pagamento', style: TextStyle(color: corCianoEletrico, fontSize: 13, fontWeight: FontWeight.bold))),
                                DropdownMenuItem(value: 'Aguardando Parcela', child: Text('⏳ Aguardando Parcela / Pagamento', style: TextStyle(color: Colors.orangeAccent, fontSize: 13, fontWeight: FontWeight.bold))),
                                DropdownMenuItem(value: 'Faturado', child: Text('✅ Quitado / Faturado', style: TextStyle(color: corVerdeWhats, fontSize: 13, fontWeight: FontWeight.bold))),
                              ],
                              onChanged: (v) => setM(() => situacaoFaturamento = v ?? 'Emitir NF'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: corCardFundo,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.amberAccent.withOpacity(0.5)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Expanded(
                                  child: Text('🏢 DADOS DO CLIENTE (O.S. + CADASTRO):', style: TextStyle(color: Colors.amberAccent, fontSize: 11.5, fontWeight: FontWeight.bold)),
                                ),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    side: const BorderSide(color: corCianoEletrico),
                                    foregroundColor: corCianoEletrico,
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  ),
                                  icon: const Icon(Icons.search, size: 14),
                                  label: const Text('Puxar Cadastrado', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                                  onPressed: () async {
                                    final listaOrdenada = List<DadosCliente>.from(_clientesCadastrados)
                                      ..sort((a, b) => a.nome.trim().toLowerCase().compareTo(b.nome.trim().toLowerCase()));
                                    String filtroCli = '';
                                    final escolhido = await showDialog<DadosCliente>(
                                      context: ctx,
                                      builder: (cCtx) => StatefulBuilder(
                                        builder: (cCtx, setC) {
                                          final fil = listaOrdenada.where((c) => filtroCli.isEmpty || c.nome.toLowerCase().contains(filtroCli) || c.documento.contains(filtroCli)).toList();
                                          return AlertDialog(
                                            backgroundColor: corCardFundo,
                                            title: const Text('Selecionar Cliente Oficial', style: TextStyle(color: corCianoEletrico, fontSize: 15, fontWeight: FontWeight.bold)),
                                            content: SizedBox(
                                              width: double.maxFinite,
                                              height: 320,
                                              child: Column(
                                                children: [
                                                  TextField(
                                                    decoration: const InputDecoration(hintText: 'Buscar nome ou CNPJ...', prefixIcon: Icon(Icons.search, size: 18), isDense: true),
                                                    onChanged: (v) => setC(() => filtroCli = v.toLowerCase()),
                                                  ),
                                                  const SizedBox(height: 8),
                                                  Expanded(
                                                    child: ListView.builder(
                                                      itemCount: fil.length,
                                                      itemBuilder: (_, idxC) {
                                                        final cl = fil[idxC];
                                                        return ListTile(
                                                          dense: true,
                                                          title: Text(cl.nome, style: const TextStyle(color: corTextoClaro, fontSize: 13, fontWeight: FontWeight.bold)),
                                                          subtitle: Text('${cl.documento.isNotEmpty ? cl.documento : "Sem CNPJ"} • ${cl.cidade}', style: const TextStyle(color: corCianoSuave, fontSize: 11)),
                                                          onTap: () => Navigator.pop(cCtx, cl),
                                                        );
                                                      },
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            actions: [TextButton(onPressed: () => Navigator.pop(cCtx), child: const Text('Fechar', style: TextStyle(color: Colors.grey)))],
                                          );
                                        },
                                      ),
                                    );
                                    if (escolhido != null) {
                                      setM(() {
                                        idClienteVinculado = escolhido.id;
                                        cliNomeC.text = escolhido.nome;
                                        cliDocC.text = escolhido.documento;
                                        cliFoneC.text = escolhido.telefone;
                                        cliEmailC.text = escolhido.email;
                                        cliEndC.text = escolhido.endereco;
                                        cliBairroC.text = escolhido.bairro;
                                        cliCidadeC.text = escolhido.cidade;
                                      });
                                    }
                                  },
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            TextField(controller: cliNomeC, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Nome / Razão Social do Condomínio *', isDense: true)),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(child: TextField(controller: cliDocC, decoration: const InputDecoration(labelText: 'CPF / CNPJ', isDense: true))),
                                const SizedBox(width: 8),
                                Expanded(child: TextField(controller: cliFoneC, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Telefone / WhatsApp', isDense: true))),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(child: TextField(controller: cliEmailC, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'E-mail (Cliente / Adm)', isDense: true))),
                                const SizedBox(width: 8),
                                Expanded(child: TextField(controller: cliCidadeC, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Cidade / UF', isDense: true))),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(flex: 2, child: TextField(controller: cliEndC, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Rua, Número e CEP', isDense: true))),
                                const SizedBox(width: 8),
                                Expanded(flex: 1, child: TextField(controller: cliBairroC, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Bairro', isDense: true))),
                              ],
                            ),
                            const SizedBox(height: 6),
                            CheckboxListTile(
                              value: atualizarCadastroCliente,
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              activeColor: corVerdeWhats,
                              checkColor: Colors.white,
                              title: const Text('Atualizar também no Cadastro Oficial de Clientes', style: TextStyle(fontSize: 11.5, color: corTextoClaro, fontWeight: FontWeight.w600)),
                              onChanged: (v) => setM(() => atualizarCadastroCliente = v ?? true),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Peças e Serviços Executados:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: corTextoClaro)),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: corCianoEletrico,
                              foregroundColor: Colors.black,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            ),
                            icon: const Icon(Icons.add, size: 16),
                            label: const Text('Adicionar Item', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                            onPressed: () => _modalItemDialog(parentCtx: ctx, onSalvar: (novo) => setM(() => itens.add(novo))),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (itens.isEmpty)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(color: corCardFundo, borderRadius: BorderRadius.circular(10)),
                          child: const Center(
                            child: Text('Nenhuma peça ou serviço listado.\nToque em "+ Adicionar Item" acima.', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey, fontSize: 13)),
                          ),
                        )
                      else
                        ListView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: itens.length,
                          itemBuilder: (_, idx) {
                            final it = itens[idx];
                            return Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              color: corCardFundo,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: Colors.white12)),
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(it.descricao, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: corTextoClaro)),
                                          const SizedBox(height: 4),
                                          Text(
                                            "${it.quantidade % 1 == 0 ? it.quantidade.toInt() : it.quantidade} un x R\$ ${it.valorUnitario.toStringAsFixed(2)} = R\$ ${it.subtotal.toStringAsFixed(2)}",
                                            style: const TextStyle(color: corCianoSuave, fontSize: 12),
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.edit, color: corCianoSuave, size: 20),
                                      tooltip: 'Editar Item',
                                      onPressed: () => _modalItemDialog(parentCtx: ctx, itemEdit: it, onSalvar: (ed) => setM(() => itens[idx] = ed)),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 20),
                                      tooltip: 'Remover',
                                      onPressed: () => setM(() => itens.removeAt(idx)),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      const SizedBox(height: 20),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        decoration: BoxDecoration(
                          color: const Color(0xFF142030),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: corCianoEletrico.withOpacity(0.6), width: 1.5),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('VALOR TOTAL DO FATURAMENTO:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: Colors.white)),
                            Text('R\$ ${totalAtualizado.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: corCianoEletrico)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 30),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _abrirEdicaoRapidaClienteNoFaturamento({
    required Map<String, dynamic> servico,
    required String cpfAtual,
    required String foneAtual,
    required String emailAtual,
    required String cepAtual,
    required String endAtual,
    required String bairroAtual,
    required String cidadeAtual,
    required void Function(DadosCliente cliSalvo) onSalvo,
  }) async {
    final cliExist = _buscarClienteDoServico(servico);
    final nomeC = TextEditingController(text: cliExist?.nome ?? (servico['cliente'] ?? '').toString());
    final respC = TextEditingController(text: cliExist?.responsavel ?? '');
    final foneC = TextEditingController(text: foneAtual.isNotEmpty ? foneAtual : (cliExist?.telefone ?? ''));
    final docC = TextEditingController(text: cpfAtual.isNotEmpty ? cpfAtual : (cliExist?.documento ?? ''));
    final emailC = TextEditingController(text: emailAtual.isNotEmpty ? emailAtual : (cliExist?.email ?? ''));
    final cepC = TextEditingController(text: cepAtual.isNotEmpty ? cepAtual : (cliExist?.cep ?? ''));
    final endC = TextEditingController(text: endAtual.isNotEmpty ? endAtual : (cliExist?.endereco ?? (servico['endereco'] ?? '').toString()));
    final baiC = TextEditingController(text: bairroAtual.isNotEmpty ? bairroAtual : (cliExist?.bairro ?? ''));
    final cidC = TextEditingController(text: cidadeAtual.isNotEmpty ? cidadeAtual : (cliExist?.cidade ?? ''));
    final compC = TextEditingController(text: cliExist?.complementoLimpo ?? '');
    final admC = TextEditingController(text: cliExist?.administradora ?? '');
    final admwC = TextEditingController(text: cliExist?.administradoraWhatsapp ?? '');
    final admeC = TextEditingController(text: cliExist?.administradoraEmail ?? '');
    bool salvandoCli = false;
    bool buscandoDoc = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (eCtx) => StatefulBuilder(
        builder: (eCtx, setE) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corCianoEletrico, width: 1.5)),
          title: Row(
            children: [
              const Icon(Icons.edit_note_rounded, color: corCianoEletrico, size: 22),
              const SizedBox(width: 8),
              const Expanded(child: Text('Editar Cadastro do Cliente', style: TextStyle(color: corCianoEletrico, fontSize: 15, fontWeight: FontWeight.bold))),
              IconButton(icon: const Icon(Icons.close, color: Colors.grey, size: 18), onPressed: () => Navigator.pop(eCtx)),
            ],
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: nomeC, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Nome do Condomínio / Cliente *', isDense: true)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: docC,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'CPF ou CNPJ *', isDense: true),
                        ),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.amberAccent), foregroundColor: Colors.amberAccent, padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10)),
                        icon: buscandoDoc
                            ? const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.amberAccent))
                            : const Icon(Icons.travel_explore, size: 15),
                        label: const Text('Puxar CNPJ', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                        onPressed: buscandoDoc
                            ? null
                            : () async {
                                final dLimpo = docC.text.replaceAll(RegExp(r'[^0-9]'), '');
                                if (dLimpo.length != 14) {
                                  ScaffoldMessenger.of(eCtx).showSnackBar(const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Digite os 14 dígitos do CNPJ para buscar na Receita!')));
                                  return;
                                }
                                setE(() => buscandoDoc = true);
                                try {
                                  final r = await http.get(Uri.parse('https://brasilapi.com.br/api/cnpj/v1/$dLimpo')).timeout(const Duration(seconds: 6));
                                  if (r.statusCode == 200) {
                                    final rec = jsonDecode(r.body);
                                    if (rec is Map) {
                                      setE(() {
                                        final cepR = (rec['cep'] ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');
                                        if (cepR.length == 8) cepC.text = cepR;
                                        final logR = (rec['logradouro'] ?? '').toString().trim();
                                        final numR = (rec['numero'] ?? '').toString().trim();
                                        if (logR.isNotEmpty) endC.text = numR.isNotEmpty ? '$logR, $numR' : logR;
                                        if ((rec['bairro'] ?? '').toString().trim().isNotEmpty) baiC.text = rec['bairro'].toString().trim();
                                        if ((rec['municipio'] ?? '').toString().trim().isNotEmpty) {
                                          final ufR = (rec['uf'] ?? 'SC').toString().trim();
                                          cidC.text = '${rec['municipio'].toString().trim()} - $ufR';
                                        }
                                      });
                                    }
                                  }
                                } catch (_) {}
                                setE(() => buscandoDoc = false);
                              },
                      ),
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
                          decoration: const InputDecoration(labelText: 'CEP (8 díg - Auto) *', isDense: true),
                          onChanged: (v) async {
                            final cLimpo = v.replaceAll(RegExp(r'[^0-9]'), '');
                            if (cLimpo.length == 8) {
                              try {
                                final rVia = await http.get(Uri.parse('https://viacep.com.br/ws/$cLimpo/json/')).timeout(const Duration(seconds: 4));
                                if (rVia.statusCode == 200) {
                                  final dVia = jsonDecode(rVia.body);
                                  if (dVia is Map && dVia['erro'] != true) {
                                    setE(() {
                                      if ((dVia['logradouro'] ?? '').toString().isNotEmpty) endC.text = dVia['logradouro'].toString();
                                      if ((dVia['bairro'] ?? '').toString().isNotEmpty) baiC.text = dVia['bairro'].toString();
                                      if ((dVia['localidade'] ?? '').toString().isNotEmpty) {
                                        final ufV = (dVia['uf'] ?? 'SC').toString().trim();
                                        cidC.text = '${dVia['localidade']} - $ufV';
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
                        child: TextField(controller: endC, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Rua e Número *', isDense: true)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: baiC, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Bairro *', isDense: true))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: cidC, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Cidade - UF *', isDense: true))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: foneC, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'WhatsApp Síndico / Cliente', isDense: true))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: emailC, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'E-mail Cliente', isDense: true))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(controller: admC, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Administradora', isDense: true)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: admwC, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'WhatsApp Administradora', isDense: true))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: admeC, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'E-mail Administradora', isDense: true))),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: salvandoCli ? null : () => Navigator.pop(eCtx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white),
              icon: salvandoCli
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.save_rounded, size: 16),
              label: const Text('Salvar Cliente', style: TextStyle(fontWeight: FontWeight.bold)),
              onPressed: salvandoCli
                  ? null
                  : () async {
                      final nomeLimpo = nomeC.text.trim();
                      if (nomeLimpo.isEmpty) return;
                      setE(() => salvandoCli = true);
                      final idFinal = cliExist?.id ?? DateTime.now().millisecondsSinceEpoch.toString();
                      final novoCli = DadosCliente(
                        id: idFinal,
                        nome: nomeLimpo,
                        responsavel: respC.text.trim(),
                        telefone: foneC.text.trim(),
                        zelador: cliExist?.zelador ?? '',
                        zeladorWhatsapp: cliExist?.zeladorWhatsapp ?? '',
                        administradora: admC.text.trim(),
                        administradoraWhatsapp: admwC.text.trim(),
                        administradoraEmail: admeC.text.trim(),
                        documento: docC.text.trim(),
                        email: emailC.text.trim(),
                        endereco: endC.text.trim(),
                        bairro: baiC.text.trim(),
                        cidade: cidC.text.trim(),
                        cep: cepC.text.trim(),
                        complemento: compC.text.trim(),
                      );

                      final locais = await CacheOffline.carregarClientesLocal();
                      locais.removeWhere((item) => (item.id != null && item.id == idFinal) || item.nome.trim().toLowerCase() == nomeLimpo.toLowerCase());
                      locais.add(novoCli);
                      locais.sort((a, b) => a.nome.trim().toLowerCase().compareTo(b.nome.trim().toLowerCase()));
                      await CacheOffline.salvarClientesLocal(locais);
                      if (mounted) setState(() => _clientesCadastrados = List.from(locais));

                      try {
                        final payload = {
                          'nome': novoCli.nome,
                          'responsavel': novoCli.responsavel,
                          'telefone': novoCli.telefone,
                          'cpf_cnpj': novoCli.documento,
                          'email': novoCli.email,
                          'endereco': novoCli.endereco,
                          'bairro': novoCli.bairro,
                          'cidade': novoCli.cidade,
                          'complemento': novoCli.complementoComExtras,
                        };
                        if (cliExist?.id != null && !cliExist!.id!.startsWith('17')) {
                          await supabase.from('clientes').update(payload).eq('id', cliExist.id!).timeout(const Duration(seconds: 6));
                        } else {
                          final bDb = await supabase.from('clientes').select('id').ilike('nome', nomeLimpo).maybeSingle().timeout(const Duration(seconds: 6));
                          if (bDb != null && bDb['id'] != null) {
                            await supabase.from('clientes').update(payload).eq('id', bDb['id']).timeout(const Duration(seconds: 6));
                          } else {
                            await supabase.from('clientes').insert(payload).timeout(const Duration(seconds: 6));
                          }
                        }
                      } catch (_) {}

                      servico['cliente'] = novoCli.nome;
                      servico['telefone'] = novoCli.telefone;
                      servico['endereco'] = novoCli.endereco;
                      onSalvo(novoCli);
                      if (eCtx.mounted) Navigator.pop(eCtx);
                    },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _modalFaturarComCobranca(Map<String, dynamic> servico) async {
    final num qtdChk = servico['quantidade'] is num ? servico['quantidade'] : 1;
    final num valChk = servico['valor_unitario'] is num ? servico['valor_unitario'] : 0;
    final double totalOriginal = (qtdChk * valChk).toDouble();

    if (totalOriginal <= 0) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Colors.redAccent,
            content: Text('⚠️ O.S. sem valor (R\$ 0,00) não pode ser faturada! Edite e adicione os valores primeiro.'),
            duration: Duration(seconds: 3),
          ),
        );
      }
      return;
    }

    final cfgFiscal = await ServicoFiscalBancario.carregarConfig();
    String cpfInicial = (servico['cpf_cnpj'] ?? '').toString().trim();
    String emailInicial = (servico['email'] ?? '').toString().trim();
    try {
      final cliNome = (servico['cliente'] ?? '').toString().trim();
      if (cliNome.isNotEmpty) {
        final locais = await CacheOffline.carregarClientesLocal();
        final localHit = locais.where((c) => c.nome.trim().toLowerCase() == cliNome.toLowerCase()).firstOrNull;
        if (localHit != null) {
          if (cpfInicial.isEmpty && localHit.documento.trim().isNotEmpty) cpfInicial = localHit.documento.trim();
          if (emailInicial.isEmpty && localHit.email.trim().isNotEmpty) emailInicial = localHit.email.trim();
        } else if (cpfInicial.isEmpty) {
          final res = await supabase.from('clientes').select('cpf_cnpj, email').ilike('nome', cliNome).maybeSingle();
          if (res != null) {
            cpfInicial = (res['cpf_cnpj'] ?? '').toString().trim();
            if (emailInicial.isEmpty) emailInicial = (res['email'] ?? '').toString().trim();
          }
        }
      }
    } catch (_) {}

    if (!mounted) return;

    final fmtData = DateFormat('dd/MM/yyyy');
    final fmtIso = DateFormat('yyyy-MM-dd');
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    final agora = DateTime.now();
    final hoje = DateTime(agora.year, agora.month, agora.day);
    final numOS = _extrairNumeroOS(servico);

    String tipoDoc = podeEmitirNfBoleto ? 'Nota Fiscal' : 'Recibo';
    String formaPagamento = 'Boleto Parcelado';
    bool recebidoNaHora = false;
    DateTime vencAVista = hoje.add(const Duration(days: 7));
    DateTime? primeiroVencBoleto;

    final planoJaSalvo = CobrancaHelper.extrairPlano((servico['descricao'] ?? '').toString());
    final cliCadInit = _buscarClienteDoServico(servico);
    final notaCtrl = TextEditingController(text: planoJaSalvo?.numeroNota ?? '');
    final cpfCtrl = TextEditingController(text: cpfInicial.isNotEmpty ? cpfInicial : (cliCadInit?.documento ?? ''));
    final emailCtrl = TextEditingController(text: emailInicial.isNotEmpty ? emailInicial : ((cliCadInit?.administradoraEmail ?? '').isNotEmpty ? cliCadInit!.administradoraEmail : (cliCadInit?.email ?? '')));
    final foneCtrl = TextEditingController(text: (servico['telefone'] ?? '').toString().isNotEmpty ? (servico['telefone'] ?? '').toString() : (cliCadInit?.telefone ?? ''));
    final String cidInitCli = (cliCadInit?.cidade ?? '').trim().isNotEmpty ? cliCadInit!.cidade.trim() : 'Itapema - SC';
    String cepInitCli = (cliCadInit?.cep ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    if (cepInitCli.length != 8) {
      final cLow = cidInitCli.toLowerCase();
      if (cLow.contains('porto belo')) cepInitCli = '88210000';
      else if (cLow.contains('bombinhas')) cepInitCli = '88215000';
      else if (cLow.contains('tijucas')) cepInitCli = '88200000';
      else if (cLow.contains('canelinha')) cepInitCli = '88230000';
      else if (cLow.contains('batista')) cepInitCli = '88240000';
      else if (cLow.contains('nova trento')) cepInitCli = '88270000';
      else if (cLow.contains('balne')) cepInitCli = '88330040';
      else if (cLow.contains('cambori')) cepInitCli = '88340001';
      else cepInitCli = '88220000';
    }
    final cepTomadorCtrl = TextEditingController(text: cepInitCli);
    final endTomadorCtrl = TextEditingController(text: (cliCadInit?.endereco ?? '').isNotEmpty ? cliCadInit!.endereco : (servico['endereco'] ?? '').toString());
    final baiTomadorCtrl = TextEditingController(text: (cliCadInit?.bairro ?? '').isNotEmpty ? cliCadInit!.bairro : 'Centro');
    final cidTomadorCtrl = TextEditingController(text: cidInitCli);

    final valorTotalCtrl = TextEditingController(text: totalOriginal.toStringAsFixed(2));
    final entradaCtrl = TextEditingController(text: '0.00');
    final qtdParcelasCtrl = TextEditingController(text: '1');
    final intervaloDiasCtrl = TextEditingController(text: '30');
    final Map<int, String> linhasSicrediGeradas = {};
    final Map<int, String> pixSicrediGerados = {};
    final Map<int, String> nossoNumSicrediGerados = {};
    if (planoJaSalvo != null && planoJaSalvo.parcelas.isNotEmpty) {
      if (planoJaSalvo.formaPagamento == 'Boleto Parcelado' || planoJaSalvo.parcelas.any((p) => p.linhaDigitavel.isNotEmpty)) {
        formaPagamento = 'Boleto Parcelado';
        qtdParcelasCtrl.text = planoJaSalvo.parcelas.length.toString();
      }
      for (final p in planoJaSalvo.parcelas) {
        if (p.linhaDigitavel.isNotEmpty) linhasSicrediGeradas[p.numero] = p.linhaDigitavel;
        if (p.qrCodePix.isNotEmpty) pixSicrediGerados[p.numero] = p.qrCodePix;
        if (p.nossoNumero.isNotEmpty) nossoNumSicrediGerados[p.numero] = p.nossoNumero;
      }
      if (linhasSicrediGeradas.isNotEmpty || nossoNumSicrediGerados.isNotEmpty) {
        try {
          primeiroVencBoleto = fmtData.parseStrict(planoJaSalvo.parcelas.first.vencimento.trim());
        } catch (_) {}
      }
    }
    final Map<int, Uint8List> boletosPdfCache = {};
    String notaIdApiRet = planoJaSalvo?.notaIdApi ?? '';
    String notaPdfUrlRet = planoJaSalvo?.notaPdfUrl ?? '';
    String notaXmlUrlRet = planoJaSalvo?.notaXmlUrl ?? '';
    Uint8List? pdfBytesRet;
    Uint8List? xmlBytesRet;
    bool desbloquearReemissaoNF = false;
    bool buscandoHistoricoNotaas = false;
    bool buscandoHistoricoSicredi = false;
    bool salvando = false;

    Future<void> salvarVinculoNotaImediato({List<ParcelaCobranca>? parcelasOverride}) async {
      try {
        final vTotTmp = double.tryParse(valorTotalCtrl.text.replaceAll(',', '.')) ?? totalOriginal;
        final List<ParcelaCobranca> parcsFinais = (parcelasOverride != null && parcelasOverride.isNotEmpty)
            ? parcelasOverride
            : ((planoJaSalvo != null && planoJaSalvo.parcelas.isNotEmpty)
                ? planoJaSalvo.parcelas
                : (formaPagamento == 'Boleto Parcelado' ? <ParcelaCobranca>[] : [ParcelaCobranca(numero: 1, valor: vTotTmp, vencimento: fmtData.format(vencAVista))]));
        final plAuto = PlanoCobranca(
          tipoDoc: tipoDoc,
          numeroNota: notaCtrl.text.trim(),
          formaPagamento: formaPagamento,
          valorTotal: vTotTmp,
          valorEntrada: double.tryParse(entradaCtrl.text.replaceAll(',', '.')) ?? 0.0,
          cpfCnpj: cpfCtrl.text.trim(),
          emailCliente: emailCtrl.text.trim(),
          notaIdApi: notaIdApiRet,
          notaPdfUrl: notaPdfUrlRet,
          notaXmlUrl: notaXmlUrlRet,
          parcelas: parcsFinais,
        );
        final descAuto = CobrancaHelper.injetarPlano((servico['descricao'] ?? '').toString(), plAuto);
        servico['descricao'] = descAuto;
        final String stExistenteVinc = (servico['status'] ?? '').toString().trim();
        final bool jaTemBolOverride = parcelasOverride != null &&
            parcelasOverride.any((p) => p.linhaDigitavel.trim().isNotEmpty || p.nossoNumero.trim().isNotEmpty);
        final String novoStImediato = jaTemBolOverride
            ? 'A Receber (0/${parcsFinais.length})'
            : ((stExistenteVinc.startsWith('A Receber') || stExistenteVinc.startsWith('Faturado'))
                ? stExistenteVinc
                : (stExistenteVinc.isNotEmpty ? stExistenteVinc : 'Pendente'));
        servico['status'] = novoStImediato;
        await _salvarOuAtualizarServicoDeOS(
          servico: servico,
          novaDescricao: descAuto,
          totalAtualizado: vTotTmp,
          novoStatusServico: novoStImediato,
          novoStatusOS: jaTemBolOverride ? CicloOSStatus.faturada : CicloOSStatus.aguardandoFaturamento,
          telefoneNovo: foneCtrl.text.trim(),
        );
        if (mounted) setState(() {});
      } catch (_) {}
    }
    bool transmitindoNF = false;
    bool transmitindoSicredi = false;
    bool reterIssqn = false;
    bool expandirParametrosFiscais = false;
    bool obraEnderecoDiferente = false;
    final obraCepC = TextEditingController();
    final obraLogC = TextEditingController();
    final obraNumC = TextEditingController();
    final obraBairroC = TextEditingController();
    final obraCidC = TextEditingController();
    final obraUfC = TextEditingController(text: 'SC');
    final codTribManualC = TextEditingController(text: cfgFiscal.codigoTributacaoNac);
    final itemNbsManualC = TextEditingController(text: cfgFiscal.itemNbs);
    final aliqIssManualC = TextEditingController(text: cfgFiscal.aliquotaIss.toStringAsFixed(2));

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) {
          final double vTotal = double.tryParse(valorTotalCtrl.text.replaceAll(',', '.')) ?? totalOriginal;
          final double vEntrada = double.tryParse(entradaCtrl.text.replaceAll(',', '.')) ?? 0.0;
          final double vAParcelar = (vEntrada <= 0 || vEntrada >= vTotal) ? vTotal : (vTotal - vEntrada);
          final int qtdP = int.tryParse(qtdParcelasCtrl.text.trim()) ?? 2;
          final int intervaloP = int.tryParse(intervaloDiasCtrl.text.trim()) ?? 30;
          final bool intervaloValido = intervaloP >= 1 && intervaloP <= 90;

          final DateTime? vencBoletoAtual = primeiroVencBoleto;
          final List<ParcelaCobranca> previewParcelas = (formaPagamento == 'Boleto Parcelado' && vencBoletoAtual != null && vAParcelar > 0 && qtdP >= 1 && intervaloValido)
              ? CobrancaHelper.gerarParcelas(
                  valorAParcelar: vAParcelar,
                  qtdParcelas: qtdP,
                  primeiroVencimento: vencBoletoAtual,
                  intervaloDias: intervaloP,
                )
              : [];

          for (final p in previewParcelas) {
            if (linhasSicrediGeradas.containsKey(p.numero)) {
              p.linhaDigitavel = linhasSicrediGeradas[p.numero]!;
            }
            if (pixSicrediGerados.containsKey(p.numero)) {
              p.qrCodePix = pixSicrediGerados[p.numero]!;
            }
            if (nossoNumSicrediGerados.containsKey(p.numero)) {
              p.nossoNumero = nossoNumSicrediGerados[p.numero]!;
            }
          }

          return Dialog.fullscreen(
            child: Scaffold(
              backgroundColor: corFundoApp,
              appBar: AppBar(
                backgroundColor: corCardFundo,
                elevation: 2,
                leading: IconButton(
                  icon: const Icon(Icons.arrow_back_ios_new, color: corCianoEletrico, size: 18),
                  tooltip: 'Voltar',
                  onPressed: () => Navigator.pop(ctx),
                ),
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Emitir Faturamento & Cobrança', style: TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.bold)),
                    Text('Cliente: ${servico['cliente'] ?? ''} ${numOS.isNotEmpty ? "• #$numOS" : ""}', style: const TextStyle(color: corCianoSuave, fontSize: 11)),
                  ],
                ),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.grey, size: 20),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              body: SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text("Cliente: ${servico['cliente'] ?? ''}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: corCianoSuave)),
                        ),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: corCianoEletrico),
                            foregroundColor: corCianoEletrico,
                            visualDensity: VisualDensity.compact,
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          ),
                          icon: const Icon(Icons.edit_note_rounded, size: 16),
                          label: const Text('Editar Cliente', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          onPressed: () => _abrirEdicaoRapidaClienteNoFaturamento(
                            servico: servico,
                            cpfAtual: cpfCtrl.text.trim(),
                            foneAtual: foneCtrl.text.trim(),
                            emailAtual: emailCtrl.text.trim(),
                            cepAtual: cepTomadorCtrl.text.trim(),
                            endAtual: endTomadorCtrl.text.trim(),
                            bairroAtual: baiTomadorCtrl.text.trim(),
                            cidadeAtual: cidTomadorCtrl.text.trim(),
                            onSalvo: (cliSalvo) {
                              setM(() {
                                if (cliSalvo.documento.isNotEmpty) cpfCtrl.text = cliSalvo.documento;
                                if (cliSalvo.telefone.isNotEmpty) foneCtrl.text = cliSalvo.telefone;
                                if (cliSalvo.administradoraEmail.isNotEmpty) {
                                  emailCtrl.text = cliSalvo.administradoraEmail;
                                } else if (cliSalvo.email.isNotEmpty) {
                                  emailCtrl.text = cliSalvo.email;
                                }
                                if (cliSalvo.cep.isNotEmpty) cepTomadorCtrl.text = cliSalvo.cep;
                                if (cliSalvo.endereco.isNotEmpty) endTomadorCtrl.text = cliSalvo.endereco;
                                if (cliSalvo.bairro.isNotEmpty) baiTomadorCtrl.text = cliSalvo.bairro;
                                if (cliSalvo.cidade.isNotEmpty) cidTomadorCtrl.text = cliSalvo.cidade;
                              });
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: cpfCtrl, decoration: const InputDecoration(labelText: 'CPF / CNPJ', isDense: true))),
                        const SizedBox(width: 8),
                        Expanded(child: TextField(controller: foneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Telefone / WhatsApp', isDense: true))),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(child: TextField(controller: emailCtrl, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'E-mail (Cliente / Adm)', isDense: true))),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: valorTotalCtrl,
                            enabled: podeVerValores,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: InputDecoration(
                              labelText: podeVerValores ? 'Valor Total (R\$)' : 'Valor Protegido',
                              isDense: true,
                            ),
                            onChanged: (_) => setM(() {}),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: endTomadorCtrl,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(labelText: 'Endereço Completo (Rua e Nº) *', isDense: true),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: cepTomadorCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'CEP do Cliente (8 díg) *', isDense: true),
                            onChanged: (v) async {
                              final cLimpo = v.replaceAll(RegExp(r'[^0-9]'), '');
                              if (cLimpo.length == 8) {
                                try {
                                  final rVia = await http.get(Uri.parse('https://viacep.com.br/ws/$cLimpo/json/')).timeout(const Duration(seconds: 4));
                                  if (rVia.statusCode == 200) {
                                    final dVia = jsonDecode(rVia.body);
                                    if (dVia is Map && dVia['erro'] != true) {
                                      setM(() {
                                        if ((dVia['logradouro'] ?? '').toString().isNotEmpty) endTomadorCtrl.text = dVia['logradouro'].toString();
                                        if ((dVia['bairro'] ?? '').toString().isNotEmpty) baiTomadorCtrl.text = dVia['bairro'].toString();
                                        if ((dVia['localidade'] ?? '').toString().isNotEmpty) {
                                          final ufV = (dVia['uf'] ?? 'SC').toString().trim();
                                          cidTomadorCtrl.text = '${dVia['localidade']} - $ufV';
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
                          child: TextField(
                            controller: cidTomadorCtrl,
                            decoration: const InputDecoration(labelText: 'Cidade - UF do Cliente *', isDense: true),
                            onChanged: (v) {
                              final cLow = v.toLowerCase();
                              if (cLow.contains('itapema')) setM(() => cepTomadorCtrl.text = '88220000');
                              else if (cLow.contains('porto belo')) setM(() => cepTomadorCtrl.text = '88210000');
                              else if (cLow.contains('bombinhas')) setM(() => cepTomadorCtrl.text = '88215000');
                              else if (cLow.contains('tijucas')) setM(() => cepTomadorCtrl.text = '88200000');
                              else if (cLow.contains('canelinha')) setM(() => cepTomadorCtrl.text = '88230000');
                              else if (cLow.contains('batista')) setM(() => cepTomadorCtrl.text = '88240000');
                              else if (cLow.contains('nova trento')) setM(() => cepTomadorCtrl.text = '88270000');
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text('1. DOCUMENTO FISCAL (CERTIFICADO A1):', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text('📄 NF', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          selected: tipoDoc == 'Nota Fiscal',
                          selectedColor: Colors.amberAccent,
                          onSelected: (_) {
                            if (!podeEmitirNfBoleto) {
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Restrito: apenas Master ou Sênior autorizado pode emitir Nota Fiscal!')),
                              );
                              return;
                            }
                            setM(() => tipoDoc = 'Nota Fiscal');
                          },
                        ),
                        ChoiceChip(
                          label: const Text('🧾 Recibo', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          selected: tipoDoc == 'Recibo',
                          selectedColor: corCianoEletrico,
                          onSelected: (_) => setM(() => tipoDoc = 'Recibo'),
                        ),
                      ],
                    ),
                    if (tipoDoc == 'Nota Fiscal') ...[
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0E1A2B),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: (cfgFiscal.temCertificado || cfgFiscal.temApiFiscal) ? corVerdeWhats.withOpacity(0.6) : Colors.amberAccent.withOpacity(0.6)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (cfgFiscal.temCertificado || cfgFiscal.temApiFiscal)
                                  ? '🔐 ${cfgFiscal.provedorFiscal} Ativo [${cfgFiscal.ambiente.toUpperCase()}]'
                                  : '⚠️ Certificado A1 não carregado (configure em Gestão de Usuários e Cargos)',
                              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: (cfgFiscal.temCertificado || cfgFiscal.temApiFiscal) ? corVerdeWhats : Colors.amberAccent),
                            ),
                            const SizedBox(height: 6),
                            // PARÂMETROS FISCAIS RECOLHÍVEIS COM 1 CLIQUE
                            Container(
                              margin: const EdgeInsets.symmetric(vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xFF142030),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: reterIssqn ? Colors.orangeAccent : Colors.white12),
                              ),
                              child: Theme(
                                data: Theme.of(ctx).copyWith(dividerColor: Colors.transparent),
                                child: ExpansionTile(
                                  dense: true,
                                  visualDensity: VisualDensity.compact,
                                  leading: Icon(Icons.settings_suggest_rounded, color: reterIssqn ? Colors.orangeAccent : corCianoSuave, size: 18),
                                  title: Text(
                                    'Parâmetros Fiscais & Obra ${reterIssqn ? "(ISS Retido)" : "(Padrão ${codTribManualC.text})"}',
                                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: reterIssqn ? Colors.orangeAccent : corCianoSuave),
                                  ),
                                  subtitle: const Text('Clique para abrir e escolher Retenção, Obra ou Códigos', style: TextStyle(fontSize: 9.5, color: Colors.grey)),
                                  children: [
                                    CheckboxListTile(
                                      value: reterIssqn,
                                      dense: true,
                                      activeColor: Colors.orangeAccent,
                                      title: const Text('Reter ISSQN pelo Condomínio?', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: corTextoClaro)),
                                      subtitle: Text(reterIssqn ? 'Condomínio desconta o ISS na fonte' : 'Padrão: Não retido (valor bruto integral)', style: const TextStyle(fontSize: 9.5, color: Colors.grey)),
                                      onChanged: (v) => setM(() => reterIssqn = v ?? false),
                                    ),
                                    CheckboxListTile(
                                      value: obraEnderecoDiferente,
                                      dense: true,
                                      activeColor: corCianoEletrico,
                                      title: const Text('Editar Município / Endereço da Obra manualmente?', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: corTextoClaro)),
                                      subtitle: const Text('Padrão: Usa endereço cadastrado do cliente', style: TextStyle(fontSize: 9.5, color: Colors.grey)),
                                      onChanged: (v) => setM(() => obraEnderecoDiferente = v ?? false),
                                    ),
                                    if (obraEnderecoDiferente)
                                      Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                        child: Column(
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(child: TextField(controller: obraCepC, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'CEP da Obra *', isDense: true))),
                                                const SizedBox(width: 6),
                                                Expanded(child: TextField(controller: obraNumC, decoration: const InputDecoration(labelText: 'Número', isDense: true))),
                                              ],
                                            ),
                                            const SizedBox(height: 6),
                                            TextField(controller: obraLogC, decoration: const InputDecoration(labelText: 'Rua da Obra *', isDense: true)),
                                            const SizedBox(height: 6),
                                            Row(
                                              children: [
                                                Expanded(child: TextField(controller: obraBairroC, decoration: const InputDecoration(labelText: 'Bairro *', isDense: true))),
                                                const SizedBox(width: 6),
                                                Expanded(child: TextField(controller: obraCidC, decoration: const InputDecoration(labelText: 'Cidade *', isDense: true))),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    Padding(
                                      padding: const EdgeInsets.all(8),
                                      child: Row(
                                        children: [
                                          Expanded(child: TextField(controller: codTribManualC, decoration: const InputDecoration(labelText: 'Cód. Trib. Nac.', isDense: true))),
                                          const SizedBox(width: 6),
                                          Expanded(child: TextField(controller: aliqIssManualC, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Alíquota ISS (%)', isDense: true), onChanged: (_) => setM(() {}))),
                                          const SizedBox(width: 6),
                                          Expanded(child: TextField(controller: itemNbsManualC, decoration: const InputDecoration(labelText: 'Item NBS', isDense: true))),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Builder(
                              builder: (_) {
                                final bool jaTemNotaRegistrada = (planoJaSalvo != null && planoJaSalvo.numeroNota.trim().isNotEmpty) ||
                                    (planoJaSalvo != null && planoJaSalvo.notaIdApi.trim().isNotEmpty) ||
                                    (servico['nota_fiscal'] ?? '').toString().trim().isNotEmpty ||
                                    notaIdApiRet.trim().isNotEmpty ||
                                    notaPdfUrlRet.trim().isNotEmpty;
                                final bool travadoContraDuplicidade = jaTemNotaRegistrada;
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SizedBox(
                                      width: double.infinity,
                                      child: ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: travadoContraDuplicidade ? Colors.grey.shade800 : Colors.amberAccent,
                                          foregroundColor: travadoContraDuplicidade ? Colors.white70 : Colors.black,
                                          disabledBackgroundColor: const Color(0xFF1B2838),
                                          disabledForegroundColor: corVerdeWhats,
                                          visualDensity: VisualDensity.compact,
                                        ),
                                        icon: transmitindoNF
                                            ? const SizedBox(width: 13, height: 13, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2))
                                            : Icon(travadoContraDuplicidade ? Icons.lock_rounded : Icons.bolt_rounded, size: 15),
                                        label: Text(
                                          travadoContraDuplicidade
                                              ? '🔒 NFS-e Nº ${notaCtrl.text} já emitida nesta O.S. (Bloqueado)'
                                              : '⚡ Emitir NF de Produção',
                                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                                        ),
                                        onPressed: (transmitindoNF || travadoContraDuplicidade)
                                            ? null
                                            : () async {
                                                setM(() => transmitindoNF = true);
                                                final discr = CobrancaHelper.montarDiscriminacaoFiscalNFSe(
                                                  servico: servico,
                                                  valorTotal: vTotal,
                                                  formaPagamento: formaPagamento,
                                                  recebidoNaHora: recebidoNaHora,
                                                  vencAVistaStr: fmtData.format(vencAVista),
                                                  valorEntrada: vEntrada,
                                                  parcelas: previewParcelas,
                                                );
                                                final aliqInformada = double.tryParse(aliqIssManualC.text.replaceAll(',', '.')) ?? cfgFiscal.aliquotaIss;
                                                String logN = endTomadorCtrl.text.trim().isNotEmpty ? endTomadorCtrl.text.trim() : (servico['endereco'] ?? '').toString();
                                                String baiN = baiTomadorCtrl.text.trim().isNotEmpty ? baiTomadorCtrl.text.trim() : 'Centro';
                                                String cidN = 'Itapema';
                                                String ufN = 'SC';
                                                final cidBruta = cidTomadorCtrl.text.trim();
                                                if (cidBruta.contains('-')) {
                                                  final sp = cidBruta.split('-');
                                                  cidN = sp[0].trim();
                                                  if (sp[1].trim().length == 2) ufN = sp[1].trim().toUpperCase();
                                                } else if (cidBruta.contains('/')) {
                                                  final sp = cidBruta.split('/');
                                                  cidN = sp[0].trim();
                                                  if (sp[1].trim().length == 2) ufN = sp[1].trim().toUpperCase();
                                                } else if (cidBruta.isNotEmpty) {
                                                  cidN = cidBruta;
                                                }
                                                String cepN = cepTomadorCtrl.text.replaceAll(RegExp(r'[^0-9]'), '');

                                                final ret = await ServicoFiscalBancario.emitirNFSeNacionalOficial(
                                                  cfg: cfgFiscal,
                                                  clienteNome: (servico['cliente'] ?? 'Cliente').toString(),
                                                  clienteDoc: cpfCtrl.text.trim(),
                                                  clienteEmail: emailCtrl.text.trim(),
                                                  discriminacaoServico: discr,
                                                  valorTotal: vTotal,
                                                  numeroOS: numOS,
                                                  codigoTributacaoPersonalizado: codTribManualC.text.trim(),
                                                  itemNbsPersonalizado: itemNbsManualC.text.trim(),
                                                  aliquotaPersonalizada: aliqInformada,
                                                  issRetidoPeloTomador: reterIssqn,
                                                  clienteLogradouro: logN,
                                                  clienteBairro: baiN,
                                                  clienteCidade: cidN,
                                                  clienteUf: ufN,
                                                  clienteCep: cepN,
                                                  obraEnderecoDiferente: obraEnderecoDiferente,
                                                  obraLogradouro: obraLogC.text.trim(),
                                                  obraNumero: obraNumC.text.trim(),
                                                  obraBairro: obraBairroC.text.trim(),
                                                  obraCidade: obraCidC.text.trim(),
                                                  obraUf: obraUfC.text.trim(),
                                                  obraCep: obraCepC.text.trim(),
                                                );
                                                setM(() => transmitindoNF = false);
                                                if (ret.sucesso) {
                                                  setM(() {
                                                    if (ret.numeroDocumento.isNotEmpty) notaCtrl.text = ret.numeroDocumento;
                                                    notaIdApiRet = ret.invoiceId;
                                                    notaPdfUrlRet = ret.pdfUrl;
                                                    notaXmlUrlRet = ret.xmlUrl;
                                                    pdfBytesRet = ret.pdfBytes;
                                                    xmlBytesRet = ret.xmlBytes;
                                                    desbloquearReemissaoNF = false;
                                                  });
                                                  await salvarVinculoNotaImediato();
                                          if (ctx.mounted) {
                                            ScaffoldMessenger.of(ctx).showSnackBar(
                                              SnackBar(
                                                backgroundColor: corVerdeWhats,
                                                content: Text(
                                                  formaPagamento == 'Boleto Parcelado'
                                                      ? '✅ ${ret.mensagem} Agora registre o(s) Boleto(s) abaixo ou clique em Enviar/Baixar!'
                                                      : '✅ ${ret.mensagem}',
                                                ),
                                              ),
                                            );

                                          }
                                                } else {
                                                  if (ctx.mounted) {
                                                    showDialog(
                                                      context: ctx,
                                                      builder: (eCtx) => AlertDialog(
                                                        backgroundColor: corCardFundo,
                                                        title: const Text('Retorno Servidor Fiscal (A1)', style: TextStyle(color: Colors.orangeAccent, fontSize: 14.5, fontWeight: FontWeight.bold)),
                                                        content: SelectableText(ret.mensagem, style: const TextStyle(color: corTextoClaro, fontSize: 12)),
                                                        actions: [TextButton(onPressed: () => Navigator.pop(eCtx), child: const Text('Fechar', style: TextStyle(color: corCianoEletrico)))],
                                                      ),
                                                    );
                                                  }
                                                }
                                              },
                                      ),
                                    ),
                                    if (jaTemNotaRegistrada)
                                      CheckboxListTile(
                                        value: desbloquearReemissaoNF,
                                        dense: true,
                                        visualDensity: VisualDensity.compact,
                                        contentPadding: EdgeInsets.zero,
                                        activeColor: Colors.redAccent,
                                        title: const Text(
                                          'Desbloquear botão para emitir outra NFS-e (apenas erro ou emergência)',
                                          style: TextStyle(fontSize: 10, color: Colors.orangeAccent, fontWeight: FontWeight.bold),
                                        ),
                                        onChanged: (v) => setM(() => desbloquearReemissaoNF = v ?? false),
                                      ),
                                  ],
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: notaCtrl,
                            decoration: InputDecoration(
                              labelText: tipoDoc == 'Nota Fiscal' ? 'Nº da Nota Fiscal *' : 'Nº do Recibo (opcional)',
                              hintText: 'Preenchido pela API ou informe manualmente',
                              isDense: true,
                            ),
                          ),
                        ),
                        if (tipoDoc == 'Nota Fiscal') ...[
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: corCianoEletrico),
                              foregroundColor: corCianoEletrico,
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                            ),
                            icon: buscandoHistoricoNotaas
                                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: corCianoEletrico))
                                : const Icon(Icons.history_rounded, size: 16),
                            label: const Text('Recuperar da Notaas', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                            onPressed: buscandoHistoricoNotaas
                                ? null
                                : () async {
                                    setM(() => buscandoHistoricoNotaas = true);
                                    final notas = await ServicoFiscalBancario.listarNotasRecentesNotaas(cfgFiscal);
                                    setM(() => buscandoHistoricoNotaas = false);
                                    if (!ctx.mounted) return;
                                    
                                    // Tenta auto-vincular se achar uma nota recente desse CNPJ ou O.S.
                                    final docAlvo = cpfCtrl.text.replaceAll(RegExp(r'\D'), '').trim();
                                    final osDigits = numOS.replaceAll(RegExp(r'\D'), '').trim();
                                    Map<String, dynamic>? notaEncontrada;
                                    for (final n in notas) {
                                      final nDoc = (n['documento'] ?? '').toString().replaceAll(RegExp(r'\D'), '').trim();
                                      final nRef = (n['referencia'] ?? '').toString().replaceAll(RegExp(r'\D'), '').trim();
                                      if ((docAlvo.isNotEmpty && nDoc == docAlvo) || (osDigits.isNotEmpty && nRef == osDigits)) {
                                        notaEncontrada = n;
                                        break;
                                      }
                                    }

                                    if (notaEncontrada != null) {
                                      setM(() {
                                        final numReal = (notaEncontrada!['numero'] ?? '').toString().trim();
                                        notaCtrl.text = (numReal.isNotEmpty && numReal.length < 20) ? numReal : (notaEncontrada!['id'] ?? '').toString();
                                        notaIdApiRet = (notaEncontrada!['id'] ?? '').toString();
                                        notaPdfUrlRet = (notaEncontrada!['pdfUrl'] ?? '').toString();
                                        notaXmlUrlRet = (notaEncontrada!['xmlUrl'] ?? '').toString();
                                      });
                                      showDialog(
                                        context: ctx,
                                        builder: (cCtx) => AlertDialog(
                                          backgroundColor: corCardFundo,
                                          title: const Row(children: [Icon(Icons.check_circle, color: corVerdeWhats, size: 20), SizedBox(width: 8), Text('Nota Recuperada!', style: TextStyle(color: corVerdeWhats, fontSize: 14))]),
                                          content: Text('NFS-e Nº ${notaCtrl.text} localizada e vinculada à O.S. com sucesso!', style: const TextStyle(color: corTextoClaro, fontSize: 12)),
                                          actions: [TextButton(onPressed: () => Navigator.pop(cCtx), child: const Text('OK', style: TextStyle(color: corCianoEletrico)))],
                                        ),
                                      );
                                      return;
                                    }

                                    if (notas.isEmpty) {
                                      showDialog(
                                        context: ctx,
                                        builder: (cCtx) => AlertDialog(
                                          backgroundColor: corCardFundo,
                                          title: const Text('Aviso Notaas', style: TextStyle(color: Colors.amberAccent, fontSize: 14)),
                                          content: const Text('Nenhuma nota recente encontrada na API. Verifique se o token de produção está ativo.', style: TextStyle(color: corTextoClaro, fontSize: 12)),
                                          actions: [TextButton(onPressed: () => Navigator.pop(cCtx), child: const Text('OK', style: TextStyle(color: corCianoEletrico)))],
                                        ),
                                      );
                                      return;
                                    }
                                    showDialog(
                                      context: ctx,
                                      builder: (hCtx) => AlertDialog(
                                        backgroundColor: corCardFundo,
                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corCianoEletrico)),
                                        title: Row(
                                          children: [
                                            const Icon(Icons.cloud_sync_rounded, color: corCianoEletrico, size: 22),
                                            const SizedBox(width: 8),
                                            const Expanded(child: Text('Histórico de Notas Emitidas (Notaas)', style: TextStyle(color: corCianoEletrico, fontSize: 14.5, fontWeight: FontWeight.bold))),
                                            IconButton(icon: const Icon(Icons.close, color: Colors.grey, size: 18), onPressed: () => Navigator.pop(hCtx)),
                                          ],
                                        ),
                                        content: SizedBox(
                                          width: double.maxFinite,
                                          height: 360,
                                          child: ListView.separated(
                                            itemCount: notas.length,
                                            separatorBuilder: (_, __) => const Divider(color: Colors.white12, height: 1),
                                            itemBuilder: (_, idx) {
                                              final item = notas[idx];
                                              final nDoc = (item['numero'] ?? '').toString();
                                              final cliN = (item['cliente'] ?? '').toString();
                                              final refN = (item['referencia'] ?? '').toString();
                                              final stN = (item['status'] ?? '').toString();
                                              final valN = item['valor'];
                                              final bool bateOS = numOS.isNotEmpty && refN.contains(numOS.replaceAll(RegExp(r'[^0-9]'), ''));
                                              return ListTile(
                                                dense: true,
                                                tileColor: bateOS ? const Color(0x2200E676) : null,
                                                leading: CircleAvatar(
                                                  backgroundColor: bateOS ? corVerdeWhats : const Color(0xFF1B2838),
                                                  child: Text(nDoc, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                                                ),
                                                title: Text(
                                                  'NFS-e Nº $nDoc • ${cliN.isNotEmpty ? cliN : "Cliente"}',
                                                  style: const TextStyle(color: corTextoClaro, fontWeight: FontWeight.bold, fontSize: 12.5),
                                                ),
                                                subtitle: Text(
                                                  'Valor: R\$ $valN | Ref: ${refN.isNotEmpty ? refN : "-"} | Status: $stN',
                                                  style: TextStyle(color: bateOS ? corVerdeWhats : Colors.grey, fontSize: 11),
                                                ),
                                                trailing: ElevatedButton(
                                                  style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white, visualDensity: VisualDensity.compact),
                                                  child: const Text('Vincular Nota', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                                  onPressed: () async {
                                                    Navigator.pop(hCtx);
                                                    setM(() {
                                                      notaCtrl.text = nDoc;
                                                      notaIdApiRet = (item['id'] ?? '').toString();
                                                      notaPdfUrlRet = (item['pdfUrl'] ?? '').toString();
                                                      notaXmlUrlRet = (item['xmlUrl'] ?? '').toString();
                                                      desbloquearReemissaoNF = false;
                                                    });
                                                    await salvarVinculoNotaImediato();
                                                    if (ctx.mounted) {
                                                      ScaffoldMessenger.of(ctx).showSnackBar(
                                                        SnackBar(backgroundColor: corVerdeWhats, content: Text('✅ NFS-e Nº $nDoc vinculada! Emita o boleto abaixo ou clique em Enviar Documentos.')),
                                                      );
                                                    }
                                                  },
                                                ),
                                              );
                                            },
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text('2. FORMA DE PAGAMENTO & BOLETO SICREDI:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                    const SizedBox(height: 6),
                    Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF142030),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: formaPagamento == 'Boleto Parcelado' ? Colors.orangeAccent : corVerdeWhats.withOpacity(0.6)),
                      ),
                      child: Theme(
                        data: Theme.of(ctx).copyWith(dividerColor: Colors.transparent),
                        child: ExpansionTile(
                          initiallyExpanded: true,
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          leading: Icon(
                            formaPagamento == 'Boleto Parcelado' ? Icons.account_balance_rounded : Icons.payments_rounded,
                            color: formaPagamento == 'Boleto Parcelado' ? Colors.orangeAccent : corVerdeWhats,
                            size: 20,
                          ),
                          title: Text(
                            formaPagamento == 'Boleto Parcelado'
                                ? (vencBoletoAtual != null ? '🏦 Boleto Sicredi (${qtdP}x • 1º Venc: ${fmtData.format(vencBoletoAtual)})' : '🏦 Boleto Sicredi (${qtdP}x • Selecione o 1º Vencimento *)')
                                : '💵 À Vista Dinheiro/Pix (A Receber • Baixa Manual)',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: formaPagamento == 'Boleto Parcelado' ? Colors.orangeAccent : corVerdeWhats,
                            ),
                          ),
                          subtitle: const Text('Boleto Sicredi via API (padrão) ou À Vista Dinheiro/Pix', style: TextStyle(fontSize: 9.5, color: Colors.grey)),
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    children: [
                                      ChoiceChip(
                                        label: const Text('🏦 Boleto Sicredi (1x à Vista ou Parcelado)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                        selected: formaPagamento == 'Boleto Parcelado',
                                        selectedColor: Colors.orangeAccent,
                                        onSelected: (_) => setM(() => formaPagamento = 'Boleto Parcelado'),
                                      ),
                                      ChoiceChip(
                                        label: const Text('💵 À Vista Dinheiro/Pix', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                        selected: formaPagamento == 'À Vista',
                                        selectedColor: corVerdeWhats,
                                        onSelected: (_) => setM(() => formaPagamento = 'À Vista'),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  if (formaPagamento == 'À Vista')
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                      decoration: BoxDecoration(
                                        color: corVerdeWhats.withOpacity(0.12),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: corVerdeWhats.withOpacity(0.45)),
                                      ),
                                      child: const Row(
                                        children: [
                                          Icon(Icons.info_outline_rounded, color: corVerdeWhats, size: 16),
                                          SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              'Ao confirmar a emissão, a O.S. será enviada para "A Receber (À Vista)" aguardando baixa manual.',
                                              style: TextStyle(color: corTextoClaro, fontSize: 11, fontWeight: FontWeight.bold),
                                            ),
                                          ),
                                        ],
                                      ),
                                    )
                                  else ...[
                                    Wrap(
                                      spacing: 6,
                                      children: [1, 2, 3, 4, 5, 6].map((n) => ChoiceChip(
                                        label: Text(n == 1 ? '1x À Vista' : '${n}x', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                                        selected: qtdP == n,
                                        selectedColor: Colors.orangeAccent,
                                        onSelected: (_) => setM(() => qtdParcelasCtrl.text = n.toString()),
                                      )).toList(),
                                    ),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        Expanded(child: TextField(controller: entradaCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Entrada Hoje (R\$)', isDense: true), onChanged: (_) => setM(() {}))),
                                        const SizedBox(width: 8),
                                        Expanded(child: TextField(controller: qtdParcelasCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Qtd. Parcelas *', isDense: true), onChanged: (_) => setM(() {}))),
                                        const SizedBox(width: 8),
                                        Expanded(child: TextField(controller: intervaloDiasCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Intervalo (dias)', isDense: true), onChanged: (_) => setM(() {}))),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    InkWell(
                                      onTap: () async {
                                        final esc = await showDatePicker(
                                          context: ctx,
                                          initialDate: vencBoletoAtual ?? hoje.add(const Duration(days: 1)),
                                          firstDate: hoje,
                                          lastDate: DateTime(2035),
                                        );
                                        if (esc != null) setM(() => primeiroVencBoleto = esc);
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF0E1A2B),
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(color: (vencBoletoAtual == null ? Colors.redAccent : Colors.orangeAccent).withOpacity(0.7)),
                                        ),
                                        child: Row(
                                          children: [
                                            Icon(Icons.event, color: vencBoletoAtual == null ? Colors.redAccent : Colors.orangeAccent, size: 16),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                vencBoletoAtual == null
                                                    ? '1º Vencimento do Boleto: Selecione a data obrigatória *'
                                                    : '1º Vencimento do Boleto: ${fmtData.format(vencBoletoAtual)}',
                                                style: TextStyle(
                                                  color: vencBoletoAtual == null ? Colors.amberAccent : Colors.orangeAccent,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                            Text(vencBoletoAtual == null ? 'Selecionar *' : 'Alterar Data', style: const TextStyle(color: corCianoSuave, fontSize: 10)),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (formaPagamento == 'Boleto Parcelado' && previewParcelas.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(color: const Color(0xFF142030), borderRadius: BorderRadius.circular(8)),
                        child: Column(
                          children: previewParcelas.map((p) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text("Boleto ${p.numero}/${previewParcelas.length} • Venc: ${p.vencimento}${p.linhaDigitavel.isNotEmpty ? ' ✅ Emitido' : ''}", style: TextStyle(fontSize: 11, color: p.linhaDigitavel.isNotEmpty ? corVerdeWhats : corTextoClaro, fontWeight: p.linhaDigitavel.isNotEmpty ? FontWeight.bold : FontWeight.normal)),
                                Text(moeda.format(p.valor), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.amberAccent)),
                              ],
                            ),
                          )).toList(),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    // BOTÃO DEDICADO DE EMISSÃO DE BOLETO SICREDI SEMPRE VISÍVEL
                    if (formaPagamento == 'Boleto Parcelado') ...[
                      Builder(
                        builder: (_) {
                          final bool todosBoletosEmitidos = previewParcelas.isNotEmpty &&
                              previewParcelas.every((p) => p.nossoNumero.trim().isNotEmpty || p.linhaDigitavel.trim().isNotEmpty);
                          return Column(
                            children: [
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: todosBoletosEmitidos ? Colors.grey.shade800 : Colors.orangeAccent,
                                    foregroundColor: todosBoletosEmitidos ? Colors.white70 : Colors.black,
                                    disabledBackgroundColor: const Color(0xFF1B2838),
                                    disabledForegroundColor: corVerdeWhats,
                                    padding: const EdgeInsets.symmetric(vertical: 11),
                                  ),
                                  icon: transmitindoSicredi
                                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2))
                                      : Icon(todosBoletosEmitidos ? Icons.lock_rounded : Icons.account_balance_rounded, size: 17),
                                  label: Text(
                                    todosBoletosEmitidos
                                        ? '🔒 Boleto(s) Sicredi já emitido(s) nesta O.S. (${previewParcelas.length}x)'
                                        : (vencBoletoAtual == null
                                            ? '🏦 Selecione o 1º Vencimento p/ Emitir Boleto (${qtdP}x)'
                                            : '🏦 Emitir Boleto(s) de Produção Sicredi (${previewParcelas.length}x)'),
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                                  ),
                                  onPressed: (transmitindoSicredi || todosBoletosEmitidos)
                                      ? null
                                      : () async {
                                          final DateTime? vencSel = primeiroVencBoleto;
                                          if (vencSel == null) {
                                            ScaffoldMessenger.of(ctx).showSnackBar(
                                              const SnackBar(
                                                backgroundColor: Colors.redAccent,
                                                content: Text('⚠️ Preencha obrigatoriamente a data do 1º Vencimento do Boleto antes de emitir!'),
                                              ),
                                            );
                                            return;
                                          }
                                          final parcelasParaEmitir = previewParcelas.isNotEmpty
                                              ? previewParcelas
                                              : CobrancaHelper.gerarParcelas(
                                                  valorAParcelar: vAParcelar > 0 ? vAParcelar : vTotal,
                                                  qtdParcelas: qtdP >= 1 ? qtdP : 1,
                                                  primeiroVencimento: vencSel,
                                                  intervaloDias: intervaloP >= 1 ? intervaloP : 30,
                                                );

                                          setM(() => transmitindoSicredi = true);
                                          String ultimoRetorno = '';
                                          int registrados = 0;

                                          String cidBol = 'Itapema';
                                          String ufBol = 'SC';
                                          final cidBrutaB = cidTomadorCtrl.text.trim();
                                          if (cidBrutaB.contains('-')) {
                                            final sp = cidBrutaB.split('-');
                                            cidBol = sp[0].trim();
                                            if (sp[1].trim().length == 2) ufBol = sp[1].trim().toUpperCase();
                                          } else if (cidBrutaB.contains('/')) {
                                            final sp = cidBrutaB.split('/');
                                            cidBol = sp[0].trim();
                                            if (sp[1].trim().length == 2) ufBol = sp[1].trim().toUpperCase();
                                          } else if (cidBrutaB.isNotEmpty) {
                                            cidBol = cidBrutaB;
                                          }
                                          final String cepBol = cepTomadorCtrl.text.replaceAll(RegExp(r'[^0-9]'), '');
                                          final String endBol = endTomadorCtrl.text.trim().isNotEmpty ? endTomadorCtrl.text.trim() : (servico['endereco'] ?? 'Centro').toString();

                                          for (final p in parcelasParaEmitir) {
                                            if (p.nossoNumero.trim().isNotEmpty || p.linhaDigitavel.trim().isNotEmpty) {
                                              p.origemBoleto = 'API_SICREDI';
                                              registrados++;
                                              continue;
                                            }

                                            DateTime dtVenc = vencSel;
                                            try { dtVenc = fmtData.parseStrict(p.vencimento); } catch (_) {}
                                            final seuNumGerado = notaCtrl.text.trim().isNotEmpty && notaCtrl.text.trim().length <= 8
                                                ? (parcelasParaEmitir.length == 1 ? 'nf${notaCtrl.text.trim()}' : 'nf${notaCtrl.text.trim()}-${p.numero}')
                                                : '${numOS.replaceAll(RegExp(r'[^0-9]'), '')}P${p.numero}';

                                            final retB = await ServicoFiscalBancario.emitirBoletoSicrediOficial(
                                              cfg: cfgFiscal,
                                              clienteNome: (servico['cliente'] ?? 'Cliente').toString(),
                                              clienteDoc: cpfCtrl.text.trim(),
                                              clienteEndereco: endBol,
                                              clienteCidade: cidBol,
                                              clienteUf: ufBol,
                                              clienteCep: cepBol,
                                              valor: p.valor,
                                              vencimentoIso: fmtIso.format(dtVenc),
                                              seuNumero: seuNumGerado,
                                            );
                                            ultimoRetorno = retB.mensagem;
                                            if (retB.sucesso) {
                                              registrados++;
                                              p.origemBoleto = 'API_SICREDI';
                                              p.seuNumero = seuNumGerado;
                                              p.situacaoBancaria = 'EM_ABERTO';
                                              p.ultimaConsultaApi = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());
                                              p.erroUltimaConsulta = '';
                                              p.linhaDigitavel = retB.codigoBarrasOuLinha;
                                              p.qrCodePix = retB.qrCodePix;
                                              p.nossoNumero = retB.numeroDocumento;
                                              p.registrarEvento('Boleto emitido oficialmente via API Sicredi (NN ${p.nossoNumero})');
                                              linhasSicrediGeradas[p.numero] = retB.codigoBarrasOuLinha;
                                              if (retB.qrCodePix.isNotEmpty) pixSicrediGerados[p.numero] = retB.qrCodePix;
                                              if (retB.numeroDocumento.isNotEmpty) nossoNumSicrediGerados[p.numero] = retB.numeroDocumento;
                                              if (retB.pdfBytes != null && retB.pdfBytes!.isNotEmpty) {
                                                boletosPdfCache[p.numero] = retB.pdfBytes!;
                                              }
                                            } else {
                                              p.erroUltimaConsulta = retB.mensagem;
                                              p.registrarEvento('Falha na emissão API Sicredi: ${retB.mensagem}');
                                              break;
                                            }
                                          }
                                          setM(() => transmitindoSicredi = false);
                                          if (registrados > 0) {
                                            await salvarVinculoNotaImediato(parcelasOverride: parcelasParaEmitir);
                                          }
                                          if (ctx.mounted) {
                                            showDialog(
                                              context: ctx,
                                              builder: (bCtx) => AlertDialog(
                                                backgroundColor: corCardFundo,
                                                title: Text(
                                                  registrados > 0 ? '✅ Boleto(s) Sicredi Emitido(s) ($registrados/${parcelasParaEmitir.length})' : '⚠️ Retorno API Sicredi',
                                                  style: TextStyle(color: registrados > 0 ? corVerdeWhats : Colors.orangeAccent, fontSize: 14.5, fontWeight: FontWeight.bold),
                                                ),
                                                content: SelectableText(ultimoRetorno, style: const TextStyle(color: corTextoClaro, fontSize: 12)),
                                                actions: [
                                                  TextButton(onPressed: () => Navigator.pop(bCtx), child: const Text('Fechar', style: TextStyle(color: Colors.grey))),
                                                  if (registrados > 0)
                                                    ElevatedButton.icon(
                                                      style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white),
                                                      icon: const Icon(Icons.share_rounded, size: 15),
                                                      label: const Text('📤 Enviar / Baixar Documentos', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                                                      onPressed: () {
                                                        Navigator.pop(bCtx);
                                                        if (ctx.mounted) Navigator.pop(ctx);
                                                        _carregarOfflineEOrcamentos();
                                                        _abrirCentralEnvioDownloadNFSe(
                                                          servico: servico,
                                                          numeroNota: notaCtrl.text.trim(),
                                                          pdfUrl: notaPdfUrlRet,
                                                          xmlUrl: notaXmlUrlRet,
                                                          pdfBytesCache: pdfBytesRet,
                                                          xmlBytesCache: xmlBytesRet,
                                                          parcelasOverride: parcelasParaEmitir,
                                                          boletosPdfCache: boletosPdfCache,
                                                        );
                                                      },
                                                    ),
                                                ],
                                              ),
                                            );
                                          }
                                        },
                                ),
                              ),
                              const SizedBox(height: 6),
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    side: const BorderSide(color: corCianoEletrico),
                                    foregroundColor: corCianoEletrico,
                                    padding: const EdgeInsets.symmetric(vertical: 9),
                                  ),
                                  icon: buscandoHistoricoSicredi
                                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: corCianoEletrico))
                                      : const Icon(Icons.history_rounded, size: 16),
                                  label: Text(
                                    buscandoHistoricoSicredi ? 'Consultando API Sicredi...' : '🔎 Recuperar Boleto já Emitido no Sicredi',
                                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                                  ),
                                  onPressed: buscandoHistoricoSicredi
                                      ? null
                                      : () async {
                                          setM(() => buscandoHistoricoSicredi = true);
                                          String nfBusca = notaCtrl.text.trim();
                                          if ((nfBusca.isEmpty || nfBusca.length >= 25) && cfgFiscal.temApiFiscal) {
                                            try {
                                              final recs = await ServicoFiscalBancario.listarNotasRecentesNotaas(cfgFiscal);
                                              for (final n in recs) {
                                                if ((n['id'] ?? '').toString() == notaIdApiRet || (n['id'] ?? '').toString() == nfBusca) {
                                                  final numR = (n['numero'] ?? '').toString().trim();
                                                  if (numR.isNotEmpty && numR.length < 20) {
                                                    nfBusca = numR;
                                                    notaCtrl.text = numR;
                                                  }
                                                  break;
                                                }
                                              }
                                            } catch (_) {}
                                          }
                                          final achados = await ServicoFiscalBancario.recuperarBoletosOSNoSicredi(
                                            cfg: cfgFiscal,
                                            numeroNota: nfBusca,
                                            numeroOS: numOS,
                                            maxParcelas: qtdP >= 1 ? qtdP : 3,
                                          );
                                          if (achados.isEmpty) {
                                            setM(() => buscandoHistoricoSicredi = false);
                                            if (ctx.mounted) {
                                              ScaffoldMessenger.of(ctx).showSnackBar(
                                                const SnackBar(backgroundColor: Colors.amber, content: Text('ℹ️ Nenhum boleto encontrado na API Sicredi para esta O.S./NF.')),
                                              );
                                            }
                                            return;
                                          }

                                          final List<ParcelaCobranca> parcsRec = [];
                                          DateTime? dtPrim;
                                          for (int idx = 0; idx < achados.length; idx++) {
                                            final b = achados[idx];
                                            final nn = (b['nossoNumero'] ?? '').toString().trim();
                                            final ld = (b['linhaDigitavel'] ?? '').toString().trim();
                                            final qr = (b['qrCode'] ?? '').toString().trim();
                                            final vencBr = (b['vencimentoBr'] ?? '').toString().trim();
                                            final valNom = (b['valorNominal'] is num) ? (b['valorNominal'] as num).toDouble() : vTotal;
                                            final bool pago = b['pago'] == true;
                                            if (idx == 0 && vencBr.isNotEmpty) {
                                              try { dtPrim = fmtData.parseStrict(vencBr); } catch (_) {}
                                            }
                                            final numP = idx + 1;
                                            if (ld.isNotEmpty) {
                                              linhasSicrediGeradas[numP] = ld;
                                              try {
                                                final pdfB = await ServicoFiscalBancario.baixarPdfBoletoSicredi(cfgFiscal, ld);
                                                if (pdfB != null && pdfB.isNotEmpty) boletosPdfCache[numP] = pdfB;
                                              } catch (_) {}
                                            }
                                            if (qr.isNotEmpty) pixSicrediGerados[numP] = qr;
                                            if (nn.isNotEmpty) nossoNumSicrediGerados[numP] = nn;
                                            parcsRec.add(ParcelaCobranca(
                                              numero: numP,
                                              valor: valNom > 0 ? valNom : vTotal,
                                              vencimento: vencBr.isNotEmpty ? vencBr : fmtData.format(hoje),
                                              paga: pago,
                                              obsBaixa: pago ? 'Baixa Confirmada Sicredi API' : '',
                                              linhaDigitavel: ld,
                                              qrCodePix: qr,
                                              nossoNumero: nn,
                                              origemBoleto: 'API_SICREDI',
                                              seuNumero: (b['seuNumero'] ?? '').toString(),
                                            ));
                                          }

                                          setM(() {
                                            buscandoHistoricoSicredi = false;
                                            qtdParcelasCtrl.text = parcsRec.length.toString();
                                            if (dtPrim != null) primeiroVencBoleto = dtPrim;
                                          });
                                          await salvarVinculoNotaImediato(parcelasOverride: parcsRec);

                                          if (ctx.mounted) {
                                            showDialog(
                                              context: ctx,
                                              builder: (rCtx) => AlertDialog(
                                                backgroundColor: corCardFundo,
                                                title: const Text('✅ Boleto(s) Recuperado(s) do Sicredi!', style: TextStyle(color: corVerdeWhats, fontSize: 14.5, fontWeight: FontWeight.bold)),
                                                content: Text(
                                                  parcsRec.map((p) => 'Parcela ${p.numero}/${parcsRec.length} • NN ${p.nossoNumero} • Venc: ${p.vencimento} • ${moeda.format(p.valor)}').join('\n'),
                                                  style: const TextStyle(color: corTextoClaro, fontSize: 12),
                                                ),
                                                actions: [TextButton(onPressed: () => Navigator.pop(rCtx), child: const Text('OK', style: TextStyle(color: corCianoEletrico)))],
                                              ),
                                            );
                                          }
                                        },
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                    // BOTAO UNIFICADO DE ENVIO (FUNCIONA PARA 1 DOCUMENTO OU OS 2 JUNTOS SEM TRAVAR!)
                    Builder(
                      builder: (_) {
                        final bool temNotaParaEnviar = notaCtrl.text.trim().isNotEmpty ||
                            notaIdApiRet.isNotEmpty ||
                            notaPdfUrlRet.isNotEmpty ||
                            notaXmlUrlRet.isNotEmpty ||
                            pdfBytesRet != null;
                        final bool temBoletoParaEnviar = boletosPdfCache.isNotEmpty ||
                            linhasSicrediGeradas.isNotEmpty ||
                            nossoNumSicrediGerados.isNotEmpty ||
                            previewParcelas.any((p) => p.linhaDigitavel.trim().isNotEmpty || p.nossoNumero.trim().isNotEmpty);

                        if (!temNotaParaEnviar && !temBoletoParaEnviar) return const SizedBox.shrink();

                        final String rotuloEnvio = (temNotaParaEnviar && temBoletoParaEnviar)
                            ? '📤 Enviar NF ${notaCtrl.text} + Boleto(s) Juntos (E-mail / WhatsApp)'
                            : (temBoletoParaEnviar
                                ? '📤 Enviar Boleto(s) Sicredi (E-mail / WhatsApp)'
                                : '📤 Enviar Nota Fiscal ${notaCtrl.text} (E-mail / WhatsApp)');

                        final List<ParcelaCobranca>? parcsEnvio = previewParcelas.isNotEmpty
                            ? previewParcelas
                            : ((planoJaSalvo != null && planoJaSalvo.parcelas.isNotEmpty) ? planoJaSalvo.parcelas : null);

                        return Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: corVerdeWhats,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(vertical: 12),
                              ),
                              icon: const Icon(Icons.send_rounded, size: 17),
                              label: Text(rotuloEnvio, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                              onPressed: () => _abrirCentralEnvioDownloadNFSe(
                                servico: servico,
                                numeroNota: notaCtrl.text.trim(),
                                pdfUrl: notaPdfUrlRet,
                                xmlUrl: notaXmlUrlRet,
                                pdfBytesCache: pdfBytesRet,
                                xmlBytesCache: xmlBytesRet,
                                parcelasOverride: parcsEnvio,
                                boletosPdfCache: boletosPdfCache,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
              bottomNavigationBar: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: const BoxDecoration(
                  color: corCardFundo,
                  border: Border(top: BorderSide(color: Colors.white12)),
                ),
                child: Row(
                  children: [
                    TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
                    const Spacer(),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11)),
                      icon: salvando
                          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                          : const Icon(Icons.check_circle, size: 16),
                      label: const Text('Confirmar Emissão', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                onPressed: salvando
                    ? null
                    : () async {
                        final numNota = notaCtrl.text.trim();
                        if (tipoDoc == 'Nota Fiscal' && numNota.isEmpty) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Informe o Nº da Nota Fiscal ou clique em Emitir NFS-e Oficial!')),
                          );
                          return;
                        }
                        if (formaPagamento == 'Boleto Parcelado' && primeiroVencBoleto == null) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(backgroundColor: Colors.redAccent, content: Text('⚠️ Preencha obrigatoriamente a data do 1º Vencimento do Boleto!')),
                          );
                          return;
                        }
                        if (formaPagamento == 'Boleto Parcelado' && (!intervaloValido || qtdP < 1 || vAParcelar <= 0)) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(backgroundColor: Colors.redAccent, content: Text('⚠️ Confira valor, quantidade de parcelas e intervalo de dias!')),
                          );
                          return;
                        }
                        // Unico fluxo de emissao de novos boletos: API Sicredi (preserva edicao de legados antigos ja existentes)
                        final planoExistenteModal = CobrancaHelper.extrairPlano((servico['descricao'] ?? '').toString());
                        final bool ehLegadoJaSalvo = planoExistenteModal != null &&
                            planoExistenteModal.formaPagamento == 'Boleto Parcelado' &&
                            planoExistenteModal.parcelas.any((p) => p.ehBoletoManualLegado);
                        if (formaPagamento == 'Boleto Parcelado' && !ehLegadoJaSalvo) {
                          final faltamEmitirApi = previewParcelas.any((p) => p.nossoNumero.trim().isEmpty && p.linhaDigitavel.trim().isEmpty);
                          if (faltamEmitirApi) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(
                                backgroundColor: Colors.orangeAccent,
                                duration: Duration(seconds: 5),
                                content: Text('⚠️ Emissão manual desativada. Clique primeiro em "Emitir Boleto(s) de Produção Sicredi" para registrar pela API!'),
                              ),
                            );
                            return;
                          }
                        }

                                                setM(() => salvando = true);
                        try {
                          late PlanoCobranca plano;
                          late String novoStatusSrv;

                          if (formaPagamento == 'À Vista') {
                            plano = PlanoCobranca(
                              tipoDoc: tipoDoc,
                              numeroNota: numNota,
                              formaPagamento: 'À Vista',
                              valorTotal: vTotal,
                              valorEntrada: 0.0,
                              cpfCnpj: cpfCtrl.text.trim(),
                              emailCliente: emailCtrl.text.trim(),
                              notaIdApi: notaIdApiRet,
                              notaPdfUrl: notaPdfUrlRet,
                              notaXmlUrl: notaXmlUrlRet,
                              parcelas: [
                                ParcelaCobranca(
                                  numero: 1,
                                  valor: vTotal,
                                  vencimento: fmtData.format(hoje),
                                  paga: false,
                                  origemBoleto: 'A_VISTA',
                                ),
                              ],
                            );
                            novoStatusSrv = 'A Receber (À Vista)';
                          } else {
                            plano = PlanoCobranca(
                              tipoDoc: tipoDoc,
                              numeroNota: numNota,
                              formaPagamento: 'Boleto Parcelado',
                              valorTotal: vTotal,
                              valorEntrada: vEntrada,
                              cpfCnpj: cpfCtrl.text.trim(),
                              emailCliente: emailCtrl.text.trim(),
                              notaIdApi: notaIdApiRet,
                              notaPdfUrl: notaPdfUrlRet,
                              notaXmlUrl: notaXmlUrlRet,
                              parcelas: previewParcelas,
                            );
                            novoStatusSrv = 'A Receber (0/${previewParcelas.length})';
                          }

                                                    final novaDesc = CobrancaHelper.injetarPlano((servico['descricao'] ?? '').toString(), plano);

                          await _salvarOuAtualizarServicoDeOS(
                            servico: servico,
                            novaDescricao: novaDesc,
                            totalAtualizado: vTotal,
                            novoStatusServico: novoStatusSrv,
                            novoStatusOS: CicloOSStatus.faturada,
                            telefoneNovo: foneCtrl.text.trim(),
                          );

                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                backgroundColor: corVerdeWhats,
                                content: Text(
                                  novoStatusSrv.startsWith('Faturado')
                                      ? '✅ Quitado e movido para Faturados!'
                                      : '📆 Emitido! Parcela(s) em Contas a Receber com alerta D+1 ativo.',
                                ),
                              ),
                            );
                            if (tipoDoc == 'Recibo' && novoStatusSrv.startsWith('Faturado')) {
                              _gerarDocDiretoDoServico({...servico, 'descricao': novaDesc, 'valor_unitario': vTotal}, 'RECIBO');
                            } else if (notaPdfUrlRet.isNotEmpty || notaXmlUrlRet.isNotEmpty || pdfBytesRet != null || boletosPdfCache.isNotEmpty || linhasSicrediGeradas.isNotEmpty) {
                              _abrirCentralEnvioDownloadNFSe(
                                servico: {...servico, 'descricao': novaDesc, 'valor_unitario': vTotal},
                                numeroNota: plano.numeroNota,
                                pdfUrl: plano.notaPdfUrl,
                                xmlUrl: plano.notaXmlUrl,
                                pdfBytesCache: pdfBytesRet,
                                xmlBytesCache: xmlBytesRet,
                                plano: plano,
                                boletosPdfCache: boletosPdfCache,
                              );
                            }
                          }
                        } catch (e) {
                          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro ao emitir: $e')));
                        } finally {
                          if (ctx.mounted) setM(() => salvando = false);
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _modalBaixarParcela(Map<String, dynamic> servico, PlanoCobranca plano, int idxParcela) async {
    final p = plano.parcelas[idxParcela];
    final fmtData = DateFormat('dd/MM/yyyy');
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    DateTime dataBaixa = DateTime.now();
    final obsC = TextEditingController();
    bool baixando = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: corVerdeWhats)),
          title: const Row(
            children: [
              Icon(Icons.account_balance_rounded, color: corVerdeWhats, size: 22),
              SizedBox(width: 8),
              Expanded(child: Text('Confirmar Baixa Bancária', style: TextStyle(color: corVerdeWhats, fontSize: 15, fontWeight: FontWeight.bold))),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text("Cliente: ${servico['cliente'] ?? ''}", style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: corTextoClaro)),
              if (plano.numeroNota.isNotEmpty) Text("${plano.tipoDoc} Nº ${plano.numeroNota}", style: const TextStyle(fontSize: 11.5, color: Colors.amberAccent)),
              const SizedBox(height: 8),
              Text("Parcela ${p.numero}/${plano.totalParcelas} • Valor: ${moeda.format(p.valor)}", style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: corCianoEletrico)),
              Text("Vencimento: ${p.vencimento}", style: const TextStyle(fontSize: 11.5, color: Colors.grey)),
              const SizedBox(height: 10),
              InkWell(
                onTap: () async {
                  final esc = await showDatePicker(
                    context: context,
                    initialDate: dataBaixa,
                    firstDate: DateTime(2020),
                    lastDate: DateTime(2035),
                    builder: (c, w) => Theme(data: ThemeData.dark().copyWith(colorScheme: const ColorScheme.dark(primary: corCianoEletrico, onPrimary: Colors.black, surface: corCardFundo)), child: w!),
                  );
                  if (esc != null) setD(() => dataBaixa = esc);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(color: const Color(0xFF142030), borderRadius: BorderRadius.circular(8), border: Border.all(color: corVerdeWhats.withOpacity(0.5))),
                  child: Row(
                    children: [
                      const Icon(Icons.calendar_today, color: corVerdeWhats, size: 15),
                      const SizedBox(width: 8),
                      Expanded(child: Text("Pago em: ${fmtData.format(dataBaixa)}", style: const TextStyle(color: corVerdeWhats, fontSize: 12, fontWeight: FontWeight.bold))),
                      const Text('Alterar', style: TextStyle(color: corCianoSuave, fontSize: 10)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: obsC,
                decoration: const InputDecoration(labelText: 'Observação bancária (opcional)', hintText: 'Ex: Caiu Banco do Brasil / Pix', isDense: true),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white),
              icon: baixando
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                  : const Icon(Icons.check_circle, size: 16),
              label: const Text('Baixar Parcela', style: TextStyle(fontWeight: FontWeight.bold)),
              onPressed: baixando
                  ? null
                  : () async {
                      setD(() => baixando = true);
                      try {
                        p.paga = true;
                        p.dataBaixa = fmtData.format(dataBaixa);
                        p.obsBaixa = obsC.text.trim();

                        final String novoStatus = plano.todasPagas
                            ? (plano.tipoDoc == 'Nota Fiscal' ? 'Faturado (NF)' : 'Faturado (Recibo)')
                            : (plano.formaPagamento == 'À Vista'
                                ? 'A Receber (À Vista)'
                                : 'A Receber (${plano.pagasCount}/${plano.totalParcelas})');

                        final novaDesc = CobrancaHelper.injetarPlano((servico['descricao'] ?? '').toString(), plano);
                        final mapBaixa = {
                          'descricao': novaDesc,
                          'status': novoStatus,
                          'data': fmtData.format(dataBaixa),
                        };
                        try {
                          await supabase.from('servicos').update(mapBaixa).eq('id', servico['id']).timeout(const Duration(seconds: 6));
                        } catch (_) {
                          await ServicoLicencaBugs.aplicarUpdateLocalEEnfileirarServico(
                            id: servico['id'],
                            numeroOS: _extrairNumeroOS(servico),
                            dados: mapBaixa,
                          );
                        }

                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              backgroundColor: corVerdeWhats,
                              content: Text(plano.todasPagas
                                  ? '✅ Última parcela baixada! Serviço 100% Faturado.'
                                  : '✅ Parcela ${p.numero}/${plano.totalParcelas} baixada com sucesso!'),
                            ),
                          );
                        }
                      } catch (e) {
                        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro: $e')));
                      } finally {
                        if (ctx.mounted) setD(() => baixando = false);
                      }
                    },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _estornarParcela(Map<String, dynamic> servico, PlanoCobranca plano, int idxParcela) async {
    final p = plano.parcelas[idxParcela];
    final conf = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Colors.amberAccent)),
        title: const Text('Estornar Parcela?', style: TextStyle(color: Colors.amberAccent, fontSize: 15, fontWeight: FontWeight.bold)),
        content: Text('Deseja reabrir a parcela ${p.numero}/${plano.totalParcelas} de "${servico['cliente']}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.amberAccent, foregroundColor: Colors.black),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sim, Estornar'),
          ),
        ],
      ),
    );
    if (conf != true) return;

    p.paga = false;
    p.dataBaixa = '';
    p.obsBaixa = '';
    final String novoStatus = plano.formaPagamento == 'À Vista'
        ? 'A Receber (À Vista)'
        : 'A Receber (${plano.pagasCount}/${plano.totalParcelas})';
    final novaDesc = CobrancaHelper.injetarPlano((servico['descricao'] ?? '').toString(), plano);
        try {
      await supabase.from('servicos').update({'descricao': novaDesc, 'status': novoStatus}).eq('id', servico['id']).timeout(const Duration(seconds: 6));
    } catch (_) {
      await ServicoLicencaBugs.aplicarUpdateLocalEEnfileirarServico(
        id: servico['id'],
        numeroOS: _extrairNumeroOS(servico),
        dados: {'descricao': novaDesc, 'status': novoStatus},
      );
    }
  }

  void _verificarEAlertarVencidasD1(List<Map<String, dynamic>> listaReceber) {
    if (_alertaD1JaMostrado || !mounted) return;
    final List<Map<String, dynamic>> vencidas = [];
    final hojeKey = DateFormat('yyyy-MM-dd').format(DateTime.now());

    for (final s in listaReceber) {
      final plano = CobrancaHelper.extrairPlano((s['descricao'] ?? '').toString());
      if (plano == null) continue;
      final cliNome = (s['cliente'] ?? 'Cliente').toString();
      final numOS = _extrairNumeroOS(s);

      for (int i = 0; i < plano.parcelas.length; i++) {
        final p = plano.parcelas[i];
        if (p.paga) continue; // Quitado: interrompe alertas imediatamente

        if (CobrancaHelper.isVencidaD1(p)) {
          vencidas.add({'servico': s, 'plano': plano, 'parcela': p, 'idx': i});
          final atraso = CobrancaHelper.diasAtraso(p);
          _registrarAlertaCobrancaCentral(
            chaveUnica: 'bol_venc_${s['id']}_${p.numero}_$hojeKey',
            numeroOS: numOS,
            cliente: cliNome,
            parcela: p,
            tituloEvento: 'Boleto Vencido ($atraso dia(s) de atraso)',
            detalhe: 'Vencimento: ${p.vencimento} • Atraso: $atraso dia(s) • ${p.ehBoletoApi ? "Monitorado via API Sicredi" : "Título Manual Legado pendente"}',
          );
        } else if (CobrancaHelper.isProximaVencimento(p)) {
          final diasRest = CobrancaHelper.diasParaVencimento(p);
          _registrarAlertaCobrancaCentral(
            chaveUnica: 'bol_prox_${s['id']}_${p.numero}_$hojeKey',
            numeroOS: numOS,
            cliente: cliNome,
            parcela: p,
            tituloEvento: diasRest == 0 ? 'Vence Hoje' : 'Vence em $diasRest dia(s)',
            detalhe: 'Vencimento: ${p.vencimento} • ${p.ehBoletoApi ? "Monitorado via API Sicredi" : "Título Manual Legado"}',
          );
        }
      }
    }
    if (vencidas.isEmpty) return;

    _alertaD1JaMostrado = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      HapticFeedback.heavyImpact();
      SystemSound.play(SystemSoundType.alert);
      _modalAlertaVencidasD1(vencidas);
    });
  }

    void _modalAlertaVencidasD1(List<Map<String, dynamic>> vencidas) {
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Colors.redAccent, width: 2)),
        title: const Row(
          children: [
            Icon(Icons.notifications_active_rounded, color: Colors.redAccent, size: 26),
            SizedBox(width: 8),
            Expanded(child: Text('🏦 Conferir no Banco (D+1)', style: TextStyle(color: Colors.redAccent, fontSize: 15.5, fontWeight: FontWeight.bold))),
          ],
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Você tem ${vencidas.length} parcela(s) com vencimento atingido há 1+ dia. Verifique no extrato bancário e dê baixa:',
                  style: const TextStyle(color: corTextoClaro, fontSize: 12),
                ),
                const SizedBox(height: 10),
                ...vencidas.map((item) {
                  final s = item['servico'] as Map<String, dynamic>;
                  final plano = item['plano'] as PlanoCobranca;
                  final p = item['parcela'] as ParcelaCobranca;
                  final idx = item['idx'] as int;
                  final atraso = CobrancaHelper.diasAtraso(p);
                  return Card(
                    color: Colors.redAccent.withOpacity(0.12),
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s['cliente'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.white)),
                          if (plano.numeroNota.isNotEmpty)
                            Text("${plano.tipoDoc} Nº ${plano.numeroNota}", style: const TextStyle(fontSize: 11, color: Colors.amberAccent)),
                          Text(
                            "Parcela ${p.numero}/${plano.totalParcelas} • ${moeda.format(p.valor)} • Venc: ${p.vencimento} (D+$atraso)",
                            style: const TextStyle(fontSize: 11.5, color: Colors.redAccent, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(side: const BorderSide(color: corVerdeWhats), foregroundColor: corVerdeWhats, visualDensity: VisualDensity.compact),
                                icon: const Icon(Icons.chat, size: 13),
                                label: const Text('Cobrar', style: TextStyle(fontSize: 10.5)),
                                onPressed: () => _abrirWhatsAppCobranca(
                                  telefone: (s['telefone'] ?? '').toString(),
                                  cliente: (s['cliente'] ?? '').toString(),
                                  numeroNota: plano.numeroNota,
                                  tipoDoc: plano.tipoDoc,
                                  parcela: p,
                                  totalParcelas: plano.totalParcelas,
                                ),
                              ),
                              const SizedBox(width: 6),
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white, visualDensity: VisualDensity.compact),
                                icon: const Icon(Icons.check, size: 13),
                                label: const Text('Baixar', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  _modalBaixarParcela(s, plano, idx);
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black),
            onPressed: () {
              Navigator.pop(ctx);
              setState(() {
                _aba = 'Receber';
                _somenteVencidasD1 = true;
              });
            },
            child: const Text('Ir para Vencidas D+1', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fechar', style: TextStyle(color: Colors.grey))),
        ],
      ),
    );
  }

  Future<void> _reverterReceberParaAFaturar(Map<String, dynamic> servico) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Colors.amberAccent)),
        title: const Row(
          children: [
            Icon(Icons.undo_rounded, color: Colors.amberAccent, size: 22),
            SizedBox(width: 8),
            Expanded(child: Text('Reverter para A Faturar?', style: TextStyle(color: Colors.amberAccent, fontSize: 16, fontWeight: FontWeight.bold))),
          ],
        ),
        content: Text(
          'Deseja cancelar o parcelamento / faturamento de "${servico['cliente']}" e retornar este item para a lista A FATURAR?',
          style: const TextStyle(color: corTextoClaro, fontSize: 13),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.amberAccent, foregroundColor: Colors.black),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sim, Reverter'),
          ),
        ],
      ),
    );

    if (confirmar != true) return;

    try {
      final descBruta = (servico['descricao'] ?? '').toString();
      final planoExistente = CobrancaHelper.extrairPlano(descBruta);
      final numOS = _extrairNumeroOS(servico);
      final bool isOS = servico['id'].toString().startsWith('os_');

      String descPreservada = CobrancaHelper.descricaoLimpa(descBruta);
      if (planoExistente != null && (planoExistente.numeroNota.isNotEmpty || planoExistente.notaIdApi.isNotEmpty)) {
        for (final p in planoExistente.parcelas) {
          p.paga = false;
          p.dataBaixa = '';
          p.obsBaixa = '';
        }
        descPreservada = CobrancaHelper.injetarPlano(descPreservada, planoExistente);
      }

      if (isOS) {
        await ServicoOS.atualizarCicloOS(
          id: servico['id_os_origem'] ?? servico['id'].toString().replaceFirst('os_', ''),
          numeroOS: numOS,
          novoStatus: CicloOSStatus.aguardandoFaturamento,
          descricaoProblema: descPreservada,
          visualizadoPeloTecnico: false,
        );
      } else {
        final dynamic idReal = int.tryParse(servico['id'].toString()) ?? servico['id'];
        await supabase.from('servicos').update({
          'status': 'Pendente',
          'descricao': descPreservada,
          'data': DateFormat('dd/MM/yyyy').format(DateTime.now()),
        }).eq('id', idReal).timeout(const Duration(seconds: 5));
      }

      servico['descricao'] = descPreservada;
      servico['status'] = 'Pendente';
      await ServicoLicencaBugs.aplicarUpdateLocalEEnfileirarServico(
        id: servico['id'],
        numeroOS: numOS,
        dados: {'status': 'Pendente', 'descricao': descPreservada},
      );

      if (mounted) {
        setState(() => _aba = 'Pendente');
        _carregarOfflineEOrcamentos();
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          backgroundColor: Colors.amber,
          content: Text('↩️ Item revertido e liberado em A Faturar (NF preservada)!'),
          duration: Duration(seconds: 2),
        ));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro ao reverter: $e')));
    }
  }

  Future<void> _alternarStatusFaturado(Map<String, dynamic> servico) async {
    final st = (servico['status'] ?? '').toString().trim();
    final bool estaFaturado = st == 'Faturado' || st == 'Quitado' || st.startsWith('Faturado');
    final numOS = _extrairNumeroOS(servico);

    if (estaFaturado) {
      final confirmar = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Colors.amberAccent)),
          title: const Text('Reverter para Pendente?', style: TextStyle(color: Colors.amberAccent, fontSize: 16, fontWeight: FontWeight.bold)),
          content: Text('Deseja retornar este serviço de "${servico['cliente']}" para a lista A Faturar?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.amberAccent, foregroundColor: Colors.black),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirmar Reversão'),
            ),
          ],
        ),
      );

      if (confirmar != true) return;

      try {
        final bool isOS = servico['id'].toString().startsWith('os_');
        if (isOS) {
          await ServicoOS.atualizarCicloOS(
            id: servico['id_os_origem'] ?? servico['id'].toString().replaceFirst('os_', ''),
            numeroOS: numOS,
            novoStatus: CicloOSStatus.aguardandoFaturamento,
            visualizadoPeloTecnico: false,
          );
        } else {
          final dynamic idReal = int.tryParse(servico['id'].toString()) ?? servico['id'];
          final descBruta = (servico['descricao'] ?? '').toString();
          final planoPres = CobrancaHelper.extrairPlano(descBruta);
          String descPres = CobrancaHelper.descricaoLimpa(descBruta);
          if (planoPres != null && (planoPres.numeroNota.isNotEmpty || planoPres.notaIdApi.isNotEmpty || planoPres.parcelas.any((p) => p.linhaDigitavel.isNotEmpty || p.nossoNumero.isNotEmpty))) {
            for (final p in planoPres.parcelas) {
              p.paga = false;
              p.dataBaixa = '';
              p.obsBaixa = '';
            }
            descPres = CobrancaHelper.injetarPlano(descPres, planoPres);
          }
          await supabase.from('servicos').update({
            'status': 'Pendente',
            'descricao': descPres,
            'data': DateFormat('dd/MM/yyyy').format(DateTime.now()),
          }).eq('id', idReal).timeout(const Duration(seconds: 5));

          if (numOS.isNotEmpty) {
            final numLimpo = numOS.replaceAll(RegExp(r'[^\d]'), '');
            if (numLimpo.isNotEmpty) {
              try {
                await supabase.from('ordens_servico').update({
                  'status': CicloOSStatus.aguardandoFaturamento,
                }).ilike('numero_os', '%$numLimpo%');
              } catch (_) {}
            }
          }
        }

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            backgroundColor: Colors.amber,
            content: Text('↩️ Serviço revertido para A Faturar (Pendente).'),
            duration: Duration(seconds: 2),
          ));
        }
      } catch (e) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro ao reverter: $e')));
      }
      return;
    }

    await _modalFaturarComCobranca(servico);
  }

  void _modalRelatorioConsolidadoDetalhado(List<Map<String, dynamic>> todosServicos) {
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    double totalPendente = 0.0;
    int qtdPendentes = 0;
    double totalAReceber = 0.0;
    int qtdAReceber = 0;
    double totalFaturado = 0.0;
    int qtdFaturados = 0;

    for (var s in todosServicos) {
      final num q = s['quantidade'] is num ? s['quantidade'] : 1;
      final num v = s['valor_unitario'] is num ? s['valor_unitario'] : 0;
      final total = q * v;
      final st = (s['status'] ?? '').toString().trim();

      if (st == 'Faturado' || st == 'Quitado' || st.startsWith('Faturado')) {
        totalFaturado += total;
        qtdFaturados++;
      } else if (st.startsWith('A Receber')) {
        final plano = CobrancaHelper.extrairPlano((s['descricao'] ?? '').toString());
        totalAReceber += plano != null ? plano.saldoRestante : total;
        qtdAReceber++;
      } else {
        totalPendente += total;
        qtdPendentes++;
      }
    }

    final double totalGeral = totalPendente + totalAReceber + totalFaturado;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: corCianoEletrico)),
        title: const Row(
          children: [
            Icon(Icons.analytics_rounded, color: corCianoEletrico, size: 24),
            SizedBox(width: 8),
            Text('Relatório Geral Completo', style: TextStyle(color: corCianoEletrico, fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0x26FFC107), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.amberAccent.withAlpha(90))),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text("🟡 A FATURAR", style: TextStyle(color: Colors.amberAccent, fontSize: 11, fontWeight: FontWeight.bold)),
                      Text("$qtdPendentes serviço(s)", style: const TextStyle(color: Colors.grey, fontSize: 10.5)),
                    ]),
                    Text(moeda.format(totalPendente), style: const TextStyle(color: Colors.amberAccent, fontSize: 14, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: Colors.orangeAccent.withOpacity(0.14), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.orangeAccent.withAlpha(90))),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text("📆 A RECEBER (PARCELAS)", style: TextStyle(color: Colors.orangeAccent, fontSize: 11, fontWeight: FontWeight.bold)),
                      Text("$qtdAReceber cobrança(s)", style: const TextStyle(color: Colors.grey, fontSize: 10.5)),
                    ]),
                    Text(moeda.format(totalAReceber), style: const TextStyle(color: Colors.orangeAccent, fontSize: 14, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: const Color(0x2625D366), borderRadius: BorderRadius.circular(10), border: Border.all(color: corVerdeWhats.withAlpha(90))),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text("✅ QUITADOS / FATURADOS", style: TextStyle(color: corVerdeWhats, fontSize: 11, fontWeight: FontWeight.bold)),
                      Text("$qtdFaturados serviço(s)", style: const TextStyle(color: Colors.grey, fontSize: 10.5)),
                    ]),
                    Text(moeda.format(totalFaturado), style: const TextStyle(color: corVerdeWhats, fontSize: 14, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0x2600D4FF), borderRadius: BorderRadius.circular(10), border: Border.all(color: corCianoEletrico, width: 1.5)),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text("🔵 MONTANTE GERAL", style: TextStyle(color: corCianoEletrico, fontSize: 11.5, fontWeight: FontWeight.bold)),
                    Text(moeda.format(totalGeral), style: const TextStyle(color: corCianoEletrico, fontSize: 16, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fechar', style: TextStyle(color: Colors.grey))),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black),
            icon: const Icon(Icons.picture_as_pdf, size: 16),
            label: const Text('Gerar Relatório PDF'),
            onPressed: () {
              Navigator.pop(ctx);
              _gerarRelatorioPdf('Consolidado Geral', todosServicos);
            },
          ),
        ],
      ),
    );
  }

  void _escolherEGerarRelatorio(List<Map<String, dynamic>> todosServicos) {
    showModalBottomSheet(
      context: context,
      backgroundColor: corCardFundo,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20)), side: BorderSide(color: corCianoEletrico)),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text("📄 Emitir Relatório Financeiro", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: corCianoEletrico)),
              const SizedBox(height: 12),
              ListTile(
                dense: true,
                leading: const CircleAvatar(backgroundColor: Color(0x33FFC107), child: Icon(Icons.pending_actions, color: Colors.amberAccent, size: 20)),
                title: const Text("Relatório de Pendentes (A Faturar)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corTextoClaro)),
                onTap: () {
                  Navigator.pop(ctx);
                  _gerarRelatorioPdf('A Faturar (Pendentes)', todosServicos.where((s) {
                    final st = (s['status'] ?? '').toString();
                    return !st.startsWith('Faturado') && st != 'Quitado' && !st.startsWith('A Receber');
                  }).toList());
                },
              ),
              ListTile(
                dense: true,
                leading: const CircleAvatar(backgroundColor: Color(0x33FF9800), child: Icon(Icons.calendar_month, color: Colors.orangeAccent, size: 20)),
                title: const Text("Relatório de Contas a Receber (À Vista / Boletos)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corTextoClaro)),
                onTap: () {
                  Navigator.pop(ctx);
                  _gerarRelatorioPdf('Contas a Receber', todosServicos.where((s) => (s['status'] ?? '').toString().startsWith('A Receber')).toList());
                },
              ),
              ListTile(
                dense: true,
                leading: const CircleAvatar(backgroundColor: Color(0x3325D366), child: Icon(Icons.check_circle, color: corVerdeWhats, size: 20)),
                title: const Text("Relatório de Faturados (Quitados)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corTextoClaro)),
                onTap: () {
                  Navigator.pop(ctx);
                  _gerarRelatorioPdf('Faturados', todosServicos.where((s) {
                    final st = (s['status'] ?? '').toString();
                    return st == 'Faturado' || st == 'Quitado' || st.startsWith('Faturado');
                  }).toList());
                },
              ),
              ListTile(
                dense: true,
                leading: const CircleAvatar(backgroundColor: Color(0x3300D4FF), child: Icon(Icons.analytics_rounded, color: corCianoEletrico, size: 20)),
                title: const Text("Relatório Completo (Consolidado)", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: corTextoClaro)),
                onTap: () {
                  Navigator.pop(ctx);
                  _modalRelatorioConsolidadoDetalhado(todosServicos);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _gerarRelatorioPdf(String tipo, List<Map<String, dynamic>> lista) async {
    if (lista.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(backgroundColor: Colors.amber, content: Text('⚠️ Não há serviços para gerar este relatório.')));
      return;
    }
    setState(() => _gerandoRelatorio = true);
    try {
      final listaLimpa = lista.map((s) {
        final copia = Map<String, dynamic>.from(s);
        copia['descricao'] = CobrancaHelper.descricaoLimpa((s['descricao'] ?? '').toString());
        return copia;
      }).toList();
      final f = await PdfEngine.gerarRelatorioFaturamentoPdf(tipoRelatorio: tipo, servicos: listaLimpa);
      final bytesRel = await f.readAsBytes();
      await ServicoArquivoUniversal.compartilharOuBaixarPdf(bytesRel, 'Relatorio_Financeiro_${CobrancaHelper.sanitizarNomeArquivo(tipo)}.pdf', 'Relatório Financeiro - $tipo');
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro ao gerar relatório: $e')));
    } finally {
      if (mounted) setState(() => _gerandoRelatorio = false);
    }
  }

  void _gerarDocDiretoDoServico(Map<String, dynamic> servico, String tipoDoc) {
    final num qtdOrig = servico['quantidade'] is num ? servico['quantidade'] : 1;
    final num unitOrig = servico['valor_unitario'] is num ? servico['valor_unitario'] : 0;
    final double valorTotalOriginal = (qtdOrig * unitOrig).toDouble();
    final String numOSOriginal = _extrairNumeroOS(servico);
    final List<ItemServico> itens = _converterDescricaoEmItens(servico['descricao']?.toString() ?? '', valorTotalOriginal);

    final clienteObj = DadosCliente(
      nome: servico['cliente'] ?? '',
      telefone: servico['telefone'] ?? '',
      documento: servico['cpf_cnpj'] ?? '',
      endereco: servico['endereco'] ?? '',
    );

    PdfEngine.gerarECompartilhar(
      tipoDoc: 'RECIBO',
      cliente: clienteObj,
      destaque: 'RECIBO DE PAGAMENTO QUITADO',
      itens: itens,
      obs: 'Atendimento técnico: ${servico['tecnico'] ?? 'Equipe Técnica'}',
    );
  }

  void _confirmarExclusaoServico(dynamic id, [Map<String, dynamic>? item]) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Colors.redAccent)),
        title: const Text('Excluir Registro?', style: TextStyle(color: Colors.redAccent, fontSize: 16, fontWeight: FontWeight.bold)),
        content: const Text('Tem certeza que deseja apagar este registro do faturamento?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            child: const Text('Sim, Excluir'),
            onPressed: () async {
              try {
                final String idStr = id.toString();
                final bool isOS = idStr.startsWith('os_');

                if (isOS) {
                  final dynamic idOS = item?['id_os_origem'] ?? int.tryParse(idStr.replaceFirst('os_', ''));
                  if (idOS != null) {
                    await supabase.from('ordens_servico').update({'status': 'Cancelada'}).eq('id', idOS);
                  }
                } else {
                  final dynamic idReal = int.tryParse(idStr) ?? id;
                  await supabase.from('servicos').delete().eq('id', idReal);
                }

                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(backgroundColor: Colors.green, content: Text('🗑️ Registro excluído com sucesso!')),
                  );
                  setState(() {});
                }
              } catch (e) {
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(backgroundColor: Colors.redAccent, content: Text('Erro ao excluir: $e')),
                  );
                }
              }
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    return Scaffold(
      body: Column(
        children: [
          const BannerOSPrime(subtituloTela: 'Faturamento & Contas a Receber', exibirBotaoVoltar: true),
          Expanded(
            child: StreamBuilder<List<Map<String, dynamic>>>(
              stream: _streamServicos,
              builder: (context, snapServicos) {
                return StreamBuilder<List<Map<String, dynamic>>>(
                  stream: _streamOS,
                  builder: (context, snapOS) {
                    final listaServicos = snapServicos.data ?? [];
                    final listaOS = snapOS.data ?? [];

                    final osNoFaturamento = listaOS.where((o) {
                      final st = (o['status'] ?? '').toString().trim().toLowerCase();
                      if (st.contains('cancel') || st.contains('exclu')) return false;
                      return st == 'aguardando faturamento' || st == 'faturada' || st == 'faturado';
                    }).toList();

                    final List<Map<String, dynamic>> todos = List.from(listaServicos);

                    for (var o in osNoFaturamento) {
                      final numOS = (o['numero_os'] ?? '').toString().trim();
                      if (numOS.isNotEmpty) {
                        final bool jaExiste = todos.any((s) => CobrancaHelper.descricaoLimpa((s['descricao'] ?? '').toString()).contains(numOS));
                        if (jaExiste) continue;
                      }
                      final st = (o['status'] ?? '').toString().trim().toLowerCase();
                      final bool ehFaturadaReal = st == 'faturada' || st == 'faturado';

                      final orcVinc = ServicoOrcamentosSalvos.encontrarPorOS(
                        _orcamentosLocais,
                        idOS: o['id'],
                        numeroOS: numOS,
                      );
                      final double valOrc = (orcVinc?['valor_total'] is num) ? (orcVinc!['valor_total'] as num).toDouble() : 0.0;
                      final String itensOrc = (orcVinc?['descricao_itens'] ?? '').toString().trim();
                      final sec = CicloOSHelper.parsearDescricao((o['descricao_problema'] ?? '').toString());
                      final descMontada = itensOrc.isNotEmpty
                          ? "[OS #$numOS] $itensOrc"
                          : "[OS #$numOS] ${sec.solicitacaoInicial}${sec.itensPecas.isNotEmpty ? ' | ${sec.itensPecas.join(' | ')}' : ''}${(o['observacao_tecnico'] != null && o['observacao_tecnico'].toString().isNotEmpty) ? ' | Laudo: ${o['observacao_tecnico']}' : ''}".trim();

                      todos.add({
                        'id': 'os_${o['id']}',
                        'id_os_origem': o['id'],
                        'numero_os': numOS,
                        'cliente': o['cliente'] ?? 'Cliente sem nome',
                        'telefone': o['telefone'] ?? '',
                        'endereco': o['endereco'] ?? '',
                        'descricao': descMontada,
                        'tecnico': o['tecnico_designado'] ?? 'Técnico',
                        'quantidade': 1,
                        'valor_unitario': valOrc,
                        'status': ehFaturadaReal ? 'Faturado' : 'Pendente',
                        'data': o['data_abertura'] ?? DateFormat('dd/MM/yyyy').format(DateTime.now()),
                      });
                    }

                    if (todos.isNotEmpty) _limparAntigos(todos);

                    double totalPendente = 0.0;
                    double totalAReceber = 0.0;
                    double totalFaturado = 0.0;
                    int qtdVencidasD1 = 0;
                    final List<Map<String, dynamic>> listaReceberGeral = [];

                    for (var s in todos) {
                      final num qtd = s['quantidade'] is num ? s['quantidade'] : 1;
                      final num val = s['valor_unitario'] is num ? s['valor_unitario'] : 0;
                      final t = (qtd * val).toDouble();

                      final planoItem = CobrancaHelper.extrairPlano((s['descricao'] ?? '').toString());
                      final bool temNfItem = planoItem != null && (
                          planoItem.numeroNota.trim().isNotEmpty ||
                          planoItem.notaIdApi.trim().isNotEmpty
                      );
                      final bool temBolItem = planoItem != null && (
                          planoItem.parcelas.any((p) => p.linhaDigitavel.trim().isNotEmpty || p.nossoNumero.trim().isNotEmpty)
                      );
                      final bool jaFaturadoOuEmitido = temNfItem || temBolItem;

                      String st = (s['status'] ?? '').toString().trim();

                      // AUTO-CURA E MIGRACAO FORCADA: Se ja tem NF ou Boleto gerado, NUNCA fica em A Faturar
                      if (temBolItem && !st.startsWith('Faturado') && !st.startsWith('A Receber')) {
                        final String stCorrigido = planoItem!.todasPagas
                            ? (planoItem.tipoDoc == 'Nota Fiscal' ? 'Faturado (NF)' : 'Faturado (Recibo)')
                            : (planoItem.formaPagamento == 'À Vista'
                                ? 'A Receber (À Vista)'
                                : 'A Receber (${planoItem.pagasCount}/${planoItem.totalParcelas})');
                        s['status'] = stCorrigido;
                        st = stCorrigido;

                        final dynamic idAlvo = s['id'];
                        final String idStr = (idAlvo ?? '').toString();
                        Future.microtask(() async {
                          try {
                            if (idStr.startsWith('os_')) {
                              final idOs = s['id_os_origem'] ?? int.tryParse(idStr.replaceFirst('os_', ''));
                              if (idOs != null) {
                                await supabase.from('ordens_servico').update({'status': CicloOSStatus.faturada}).eq('id', idOs);
                              }
                            } else if (idAlvo != null) {
                              final idNum = int.tryParse(idStr) ?? idAlvo;
                              await supabase.from('servicos').update({'status': stCorrigido}).eq('id', idNum);
                            }
                          } catch (_) {}
                        });
                      }
                      if (st == 'Faturado' || st == 'Quitado' || st.startsWith('Faturado')) {
                        totalFaturado += t;
                      } else if (st.startsWith('A Receber')) {
                        listaReceberGeral.add(s);
                        final plano = CobrancaHelper.extrairPlano((s['descricao'] ?? '').toString());
                        totalAReceber += plano != null ? plano.saldoRestante : t;
                        if (plano != null) {
                          qtdVencidasD1 += plano.parcelas.where(CobrancaHelper.isVencidaD1).length;
                          if (plano.parcelas.any((p) => !p.paga && p.nossoNumero.trim().isNotEmpty && !_boletosConsultadosSessao.contains(p.nossoNumero.trim()))) {
                            Future.microtask(() => _verificarBaixasAutomaticasSicredi(listaReceberGeral));
                          }
                        }
                      } else {
                        totalPendente += t;
                      }
                    }

                    _verificarEAlertarVencidasD1(listaReceberGeral);

                    final listaFiltrada = todos.where((s) {
                      final st = (s['status'] ?? 'Pendente').toString().trim();
                      final bool isQuitado = st == 'Faturado' || st == 'Quitado' || st.startsWith('Faturado');
                      final bool isReceber = st.startsWith('A Receber');

                      if (_aba == 'Pendente') {
                        final plChecagem = CobrancaHelper.extrairPlano((s['descricao'] ?? '').toString());
                        final bool jaTemBoletoEmitido = plChecagem != null &&
                            plChecagem.parcelas.any((p) => p.linhaDigitavel.trim().isNotEmpty || p.nossoNumero.trim().isNotEmpty);
                        if (isQuitado || isReceber || jaTemBoletoEmitido) return false;
                      } else if (_aba == 'Receber') {
                        if (!isReceber) return false;
                        if (_somenteVencidasD1) {
                          final plano = CobrancaHelper.extrairPlano((s['descricao'] ?? '').toString());
                          if (plano == null || !plano.parcelas.any(CobrancaHelper.isVencidaD1)) return false;
                        }
                      } else {
                        if (!isQuitado) return false;
                      }

                      if (_filtroPesquisa.isEmpty) return true;
                      final c = (s['cliente'] ?? '').toString().toLowerCase();
                      final d = (s['descricao'] ?? '').toString().toLowerCase();
                      final t = (s['tecnico'] ?? '').toString().toLowerCase();
                      final docF = _obterCpfCnpjServico(s, CobrancaHelper.extrairPlano((s['descricao'] ?? '').toString())).toLowerCase();
                      return c.contains(_filtroPesquisa) || d.contains(_filtroPesquisa) || t.contains(_filtroPesquisa) || docF.contains(_filtroPesquisa);
                    }).toList();

                    final bool selPendente = _aba == 'Pendente';
                    final bool selReceber = _aba == 'Receber';
                    final bool selFaturado = _aba == 'Faturado';

                    return Column(
                      children: [
                        if (qtdVencidasD1 > 0)
                          InkWell(
                            onTap: () => setState(() {
                              _aba = 'Receber';
                              _somenteVencidasD1 = true;
                            }),
                            child: Container(
                              width: double.infinity,
                              margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: Colors.redAccent.withOpacity(0.22),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: Colors.redAccent, width: 1.5),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.notifications_active, color: Colors.redAccent, size: 18),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      "⚠️ $qtdVencidasD1 PARCELA(S) VENCIDA(S) (D+1) — CONFERIR NO BANCO!",
                                      style: const TextStyle(color: Colors.redAccent, fontSize: 11, fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                  const Text('VER', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                                ],
                              ),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: InkWell(
                                  onTap: () => setState(() => _aba = 'Pendente'),
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: selPendente ? const Color(0x3DFFC107) : const Color(0x14FFC107),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: selPendente ? Colors.amberAccent : Colors.amberAccent.withOpacity(0.3), width: selPendente ? 2 : 1),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text("A FATURAR", style: TextStyle(color: Colors.amberAccent, fontSize: 9, fontWeight: FontWeight.bold)),
                                        Text(podeVerValores ? moeda.format(totalPendente) : "R\\\$ ***", maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.amberAccent, fontSize: 12, fontWeight: FontWeight.bold)),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: InkWell(
                                  onTap: () => setState(() => _aba = 'Receber'),
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: selReceber ? Colors.orangeAccent.withOpacity(0.24) : Colors.orangeAccent.withOpacity(0.08),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: selReceber ? Colors.orangeAccent : Colors.orangeAccent.withOpacity(0.3), width: selReceber ? 2 : 1),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            const Text("A RECEBER", style: TextStyle(color: Colors.orangeAccent, fontSize: 9, fontWeight: FontWeight.bold)),
                                            if (qtdVencidasD1 > 0)
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                                decoration: BoxDecoration(color: Colors.redAccent, borderRadius: BorderRadius.circular(6)),
                                                child: Text('$qtdVencidasD1', style: const TextStyle(color: Colors.white, fontSize: 8.5, fontWeight: FontWeight.bold)),
                                              ),
                                          ],
                                        ),
                                        Text(podeVerValores ? moeda.format(totalAReceber) : "R\\\$ ***", maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.orangeAccent, fontSize: 12, fontWeight: FontWeight.bold)),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 5),
                              Expanded(
                                child: InkWell(
                                  onTap: () => setState(() => _aba = 'Faturado'),
                                  borderRadius: BorderRadius.circular(10),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: selFaturado ? const Color(0x3D25D366) : const Color(0x1425D366),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: selFaturado ? corVerdeWhats : corVerdeWhats.withOpacity(0.3), width: selFaturado ? 2 : 1),
                                    ),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Text("FATURADO", style: TextStyle(color: corVerdeWhats, fontSize: 9, fontWeight: FontWeight.bold)),
                                        Text(podeVerValores ? moeda.format(totalFaturado) : "R\\\$ ***", maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: corVerdeWhats, fontSize: 12, fontWeight: FontWeight.bold)),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 5),
                              IconButton(
                                tooltip: 'Relatórios PDF',
                                icon: _gerandoRelatorio
                                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: corCianoEletrico, strokeWidth: 2))
                                    : const Icon(Icons.print, color: corCianoEletrico, size: 22),
                                onPressed: _gerandoRelatorio ? null : () => _escolherEGerarRelatorio(todos),
                              ),
                            ],
                          ),
                        ),
                        if (selReceber && qtdVencidasD1 > 0)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                            child: Row(
                              children: [
                                FilterChip(
                                  label: Text('⚠️ Só Vencidas D+1 ($qtdVencidasD1)', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                  selected: _somenteVencidasD1,
                                  selectedColor: Colors.redAccent.withOpacity(0.35),
                                  onSelected: (v) => setState(() => _somenteVencidasD1 = v),
                                ),
                              ],
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                          child: TextField(
                            decoration: const InputDecoration(
                              hintText: 'Filtrar por cliente, técnico, NF ou O.S...',
                              prefixIcon: Icon(Icons.search, color: corCianoEletrico, size: 18),
                              isDense: true,
                            ),
                            onChanged: (v) => setState(() => _filtroPesquisa = v.toLowerCase()),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Expanded(
                          child: RefreshIndicator(
                            onRefresh: () async {
                              await CacheOffline.sincronizarFilaComNuvem();
                              await _carregarOfflineEOrcamentos();
                            },
                            child: ListView(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                              children: [
                                if (_aba == 'Pendente' && _offline.isNotEmpty) ...[
                                  ..._offline.map((s) => Card(
                                        child: ListTile(
                                          dense: true,
                                          title: Text(s['cliente'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                          subtitle: Text("${s['descricao']}\n🟡 Salvo no Celular (Offline)", style: const TextStyle(color: Colors.amberAccent, fontSize: 11)),
                                        ),
                                      )),
                                  const Divider(color: corCianoEletrico),
                                ],
                                if (listaFiltrada.isEmpty)
                                  const Padding(padding: EdgeInsets.all(32), child: Center(child: Text('Nenhum registro nesta aba no momento.', style: TextStyle(color: Colors.grey, fontSize: 13))))
                                else
                                  ...listaFiltrada.map((s) {
                                    final num qtd = s['quantidade'] is num ? s['quantidade'] : 1;
                                    final num unit = s['valor_unitario'] is num ? s['valor_unitario'] : 0;
                                    final num totalValor = qtd * unit;
                                    final bool semPreco = totalValor <= 0;
                                    final String stAtual = (s['status'] ?? 'Pendente').toString().trim();
                                    final bool fat = stAtual == 'Faturado' || stAtual == 'Quitado' || stAtual.startsWith('Faturado');
                                    final bool emReceber = stAtual.startsWith('A Receber');
                                    final String tecnico = s['tecnico']?.toString() ?? 'Escritório';
                                    final String numOS = _extrairNumeroOS(s);
                                    final descLimpa = CobrancaHelper.descricaoLimpa((s['descricao'] ?? '').toString());
                                    final plano = CobrancaHelper.extrairPlano((s['descricao'] ?? '').toString());
                                    final bool temVencidaD1 = plano != null && plano.parcelas.any(CobrancaHelper.isVencidaD1);

                                    Color corBadge = Colors.amberAccent;
                                    if (stAtual == 'Emitir Recibo') corBadge = corCianoEletrico;
                                    if (emReceber) corBadge = temVencidaD1 ? Colors.redAccent : Colors.orangeAccent;
                                    if (fat) corBadge = corVerdeWhats;

                                    return Card(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                        side: BorderSide(color: temVencidaD1 ? Colors.redAccent : Colors.white12, width: temVencidaD1 ? 1.5 : 1),
                                      ),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(10),
                                        onTap: () => _modalDetalhesServicoCompleto(s),
                                        child: Padding(
                                          padding: const EdgeInsets.all(10),
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                                                Expanded(
                                                  child: Row(
                                                    children: [
                                                      if (numOS.isNotEmpty)
                                                        Container(
                                                          margin: const EdgeInsets.only(right: 6),
                                                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                                          decoration: BoxDecoration(color: Colors.orangeAccent.withOpacity(0.2), borderRadius: BorderRadius.circular(4)),
                                                          child: Text("#$numOS", style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.orangeAccent, fontSize: 11)),
                                                        ),
                                                      Expanded(
                                                        child: Text(s['cliente'] ?? '', style: const TextStyle(fontWeight: FontWeight.bold, color: corTextoClaro, fontSize: 14.5)),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                Column(
                                                  crossAxisAlignment: CrossAxisAlignment.end,
                                                  children: [
                                                    Text(
                                                      semPreco ? 'Aguardando Valor' : (podeVerValores ? moeda.format(emReceber && plano != null ? plano.saldoRestante : totalValor) : 'R\\\$ ***'),
                                                      style: TextStyle(fontWeight: FontWeight.bold, color: semPreco ? Colors.amberAccent : (fat ? corVerdeWhats : (emReceber ? Colors.orangeAccent : corCianoEletrico)), fontSize: 14),
                                                    ),
                                                    Container(
                                                      margin: const EdgeInsets.only(top: 2),
                                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                                      decoration: BoxDecoration(
                                                        color: corBadge.withOpacity(0.18),
                                                        borderRadius: BorderRadius.circular(4),
                                                        border: Border.all(color: corBadge.withOpacity(0.5)),
                                                      ),
                                                      child: Text(
                                                        temVencidaD1 ? '⚠️ VENCIDA D+1' : stAtual.toUpperCase(),
                                                        style: TextStyle(color: corBadge, fontSize: 9, fontWeight: FontWeight.bold),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ]),
                                              Builder(builder: (_) {
                                                final docCard = _obterCpfCnpjServico(s, plano);
                                                return Padding(
                                                  padding: const EdgeInsets.only(top: 3),
                                                  child: Text(
                                                    docCard.isNotEmpty
                                                        ? "📄 CPF/CNPJ: $docCard"
                                                        : "📄 CPF/CNPJ: Não cadastrado (use Editar p/ vincular)",
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      color: docCard.isNotEmpty ? Colors.white70 : Colors.amberAccent,
                                                      fontWeight: FontWeight.w600,
                                                    ),
                                                  ),
                                                );
                                              }),
                                              if (plano != null && plano.numeroNota.isNotEmpty)
                                                Padding(
                                                  padding: const EdgeInsets.only(top: 2),
                                                  child: Text(
                                                    "🧾 ${plano.tipoDoc} Nº ${plano.numeroNota} • ${plano.formaPagamento}",
                                                    style: const TextStyle(fontSize: 11, color: Colors.amberAccent, fontWeight: FontWeight.bold),
                                                  ),
                                                ),
                                              if (s['endereco'] != null && s['endereco'].toString().isNotEmpty)
                                                Padding(padding: const EdgeInsets.only(top: 2), child: Text("📍 ${s['endereco']}", style: const TextStyle(fontSize: 11, color: corCianoSuave))),
                                              const SizedBox(height: 4),
                                              Row(children: [
                                                const Icon(Icons.person_pin, size: 13, color: corCianoSuave),
                                                const SizedBox(width: 4),
                                                Text("Técnico: $tecnico", style: const TextStyle(color: corCianoSuave, fontSize: 11, fontWeight: FontWeight.bold)),
                                                const Spacer(),
                                                Text("Data: ${s['data'] ?? ''}", style: const TextStyle(fontSize: 10, color: Colors.grey)),
                                              ]),
                                              const SizedBox(height: 6),
                                              Container(
                                                width: double.infinity,
                                                padding: const EdgeInsets.all(8),
                                                decoration: BoxDecoration(color: const Color(0x33000000), borderRadius: BorderRadius.circular(6)),
                                                child: Text(
                                                  descLimpa.replaceAll(RegExp(r'\[?(?:OS|O\.S\.)[-\s#]*\d+[^\]]*\]?[-:\s]*', caseSensitive: false), '').replaceAll(RegExp(r'\[(?:Obs\.?\s*Torre|TORRE|ADMIN|DEVOLVIDO|MOTIVO|RETORNO|PENDÊNCIA|AGUARDANDO|MSG|MENSAGEM)[^\]]*\][:\s-]*', caseSensitive: false), '').trim().replaceAll(' | ', '\n• '),
                                                  style: const TextStyle(fontSize: 12, color: corTextoClaro),
                                                ),
                                              ),
                                              if (emReceber && plano != null && plano.parcelas.isNotEmpty) ...[
                                                const SizedBox(height: 8),
                                                Text("Parcelas (${plano.pagasCount}/${plano.totalParcelas} pagas):", style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: corCianoEletrico)),
                                                const SizedBox(height: 4),
                                                ...plano.parcelas.asMap().entries.map((entry) {
                                                  final idxP = entry.key;
                                                  final p = entry.value;
                                                  final vencD1 = CobrancaHelper.isVencidaD1(p);
                                                  return Container(
                                                    margin: const EdgeInsets.only(bottom: 4),
                                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                                    decoration: BoxDecoration(
                                                      color: p.paga ? corVerdeWhats.withOpacity(0.1) : (vencD1 ? Colors.redAccent.withOpacity(0.15) : const Color(0xFF142030)),
                                                      borderRadius: BorderRadius.circular(6),
                                                      border: Border.all(color: p.paga ? corVerdeWhats.withOpacity(0.4) : (vencD1 ? Colors.redAccent : Colors.white12)),
                                                    ),
                                                    child: Row(
                                                      children: [
                                                        Expanded(
                                                          child: Column(
                                                            crossAxisAlignment: CrossAxisAlignment.start,
                                                            children: [
                                                              Text(
                                                                "Parc. ${p.numero}/${plano.totalParcelas} • ${moeda.format(p.valor)}",
                                                                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: p.paga ? corVerdeWhats : (vencD1 ? Colors.redAccent : corTextoClaro)),
                                                              ),
                                                              Text(
                                                                p.paga
                                                                    ? "✅ Baixada em ${p.dataBaixa}${p.obsBaixa.isNotEmpty ? ' (${p.obsBaixa})' : ''}"
                                                                    : (vencD1 ? "🚨 Venceu ${p.vencimento} (D+${CobrancaHelper.diasAtraso(p)})" : "Vence em ${p.vencimento}"),
                                                                style: TextStyle(fontSize: 10.5, color: p.paga ? corVerdeWhats : (vencD1 ? Colors.redAccent : Colors.grey)),
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                        if (!p.paga) ...[
                                                          IconButton(
                                                            visualDensity: VisualDensity.compact,
                                                            tooltip: 'Cobrar no WhatsApp',
                                                            icon: const Icon(Icons.chat, color: corVerdeWhats, size: 17),
                                                            onPressed: () => _abrirWhatsAppCobranca(
                                                              telefone: (s['telefone'] ?? '').toString(),
                                                              cliente: (s['cliente'] ?? '').toString(),
                                                              numeroNota: plano.numeroNota,
                                                              tipoDoc: plano.tipoDoc,
                                                              parcela: p,
                                                              totalParcelas: plano.totalParcelas,
                                                            ),
                                                          ),
                                                          ElevatedButton(
                                                            style: ElevatedButton.styleFrom(
                                                              backgroundColor: vencD1 ? Colors.redAccent : corVerdeWhats,
                                                              foregroundColor: Colors.white,
                                                              visualDensity: VisualDensity.compact,
                                                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                                            ),
                                                            onPressed: () => _modalBaixarParcela(s, plano, idxP),
                                                            child: const Text('Baixar', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                                                          ),
                                                        ] else
                                                          TextButton(
                                                            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                                                            onPressed: () => _estornarParcela(s, plano, idxP),
                                                            child: const Text('Estornar', style: TextStyle(fontSize: 10, color: Colors.amberAccent)),
                                                          ),
                                                      ],
                                                    ),
                                                  );
                                                }),
                                              ],
                                              const Divider(height: 12),
                                              SingleChildScrollView(
                                                scrollDirection: Axis.horizontal,
                                                child: Row(
                                                  children: [
                                                    if (!fat) ...[
                                                      if (podeVerValores) OutlinedButton.icon(
                                                        style: OutlinedButton.styleFrom(
                                                          side: const BorderSide(color: Colors.amberAccent, width: 1),
                                                          foregroundColor: Colors.amberAccent,
                                                          visualDensity: VisualDensity.compact,
                                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                        ),
                                                        icon: const Icon(Icons.attach_money, size: 15),
                                                        label: const Text('Editar', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                                                        onPressed: () => _modalGerenciarItensDoServico(s),
                                                      ),
                                                      const SizedBox(width: 4),
                                                      if (emReceber) ...[
                                                        OutlinedButton.icon(
                                                          style: OutlinedButton.styleFrom(
                                                            side: const BorderSide(color: Colors.amberAccent, width: 1),
                                                            foregroundColor: Colors.amberAccent,
                                                            visualDensity: VisualDensity.compact,
                                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                          ),
                                                          icon: const Icon(Icons.undo, size: 13),
                                                          label: const Text('Reverter', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                                          onPressed: () => _reverterReceberParaAFaturar(s),
                                                        ),
                                                        const SizedBox(width: 4),
                                                        if (plano != null && plano.formaPagamento == 'Boleto Parcelado' && !plano.parcelas.any((p) => p.linhaDigitavel.trim().isNotEmpty || p.nossoNumero.trim().isNotEmpty)) ...[
                                                          OutlinedButton.icon(
                                                            style: OutlinedButton.styleFrom(
                                                              side: const BorderSide(color: Colors.orangeAccent, width: 1),
                                                              foregroundColor: Colors.orangeAccent,
                                                              visualDensity: VisualDensity.compact,
                                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                            ),
                                                            icon: const Icon(Icons.account_balance_rounded, size: 13),
                                                            label: const Text('Emitir Boleto', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                                            onPressed: () => _modalFaturarComCobranca(s),
                                                          ),
                                                          const SizedBox(width: 4),
                                                        ],
                                                        OutlinedButton.icon(
                                                          style: OutlinedButton.styleFrom(
                                                            side: const BorderSide(color: Colors.redAccent, width: 1),
                                                            foregroundColor: Colors.redAccent,
                                                            visualDensity: VisualDensity.compact,
                                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                          ),
                                                          icon: const Icon(Icons.rule_folder_rounded, size: 13),
                                                          label: const Text('Cancelar NF/Bol', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                                          onPressed: () {
                                                            final osRef = _extrairNumeroOS(s);
                                                            Navigator.push(
                                                              context,
                                                              MaterialPageRoute(
                                                                builder: (_) => TelaCancelamentosFiscaisBancarios(
                                                                  servicoInicial: s,
                                                                  filtroNumeroOS: osRef,
                                                                  filtroNumeroNota: plano?.numeroNota,
                                                                  abaInicial: 0,
                                                                ),
                                                              ),
                                                            ).then((_) {
                                                              if (mounted) _carregarOfflineEOrcamentos();
                                                            });
                                                          },
                                                        ),
                                                        const SizedBox(width: 4),
                                                      ],
                                                      OutlinedButton.icon(
                                                        style: OutlinedButton.styleFrom(
                                                          side: const BorderSide(color: Colors.orangeAccent, width: 1),
                                                          foregroundColor: Colors.orangeAccent,
                                                          visualDensity: VisualDensity.compact,
                                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                        ),
                                                        icon: const Icon(Icons.alt_route_rounded, size: 13),
                                                        label: const Text('Enviar', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                                                        onPressed: () => _modalEnviarParaGerirCiclo(s),
                                                      ),
                                                      const SizedBox(width: 4),
                                                    ],
                                                    if (plano != null && (plano.notaPdfUrl.isNotEmpty || plano.notaXmlUrl.isNotEmpty || plano.parcelas.any((p) => p.linhaDigitavel.trim().isNotEmpty))) ...[
                                                      OutlinedButton.icon(
                                                        style: OutlinedButton.styleFrom(
                                                          side: const BorderSide(color: corVerdeWhats, width: 1),
                                                          foregroundColor: corVerdeWhats,
                                                          visualDensity: VisualDensity.compact,
                                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                        ),
                                                        icon: const Icon(Icons.file_present_rounded, size: 14),
                                                        label: Text(
                                                          (plano.notaPdfUrl.isNotEmpty || plano.notaXmlUrl.isNotEmpty) && plano.parcelas.any((p) => p.linhaDigitavel.trim().isNotEmpty)
                                                              ? 'NF+Bol'
                                                              : 'NF / Boleto',
                                                          style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold),
                                                        ),
                                                        onPressed: () => _abrirCentralEnvioDownloadNFSe(
                                                          servico: s,
                                                          numeroNota: plano.numeroNota,
                                                          pdfUrl: plano.notaPdfUrl,
                                                          xmlUrl: plano.notaXmlUrl,
                                                          plano: plano,
                                                        ),
                                                      ),
                                                      const SizedBox(width: 4),
                                                    ],
                                                    OutlinedButton.icon(
                                                      style: OutlinedButton.styleFrom(
                                                        side: BorderSide(color: corCianoEletrico.withOpacity(0.6), width: 1),
                                                        foregroundColor: corCianoEletrico,
                                                        visualDensity: VisualDensity.compact,
                                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                      ),
                                                      icon: const Icon(Icons.receipt_long, size: 14),
                                                      label: const Text('Recibo', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                                                      onPressed: () => _gerarDocDiretoDoServico(s, 'RECIBO'),
                                                    ),

                                                    const SizedBox(width: 4),
                                                    if (!emReceber) ...[
                                                       if (fat)
                                                         OutlinedButton.icon(
                                                           style: OutlinedButton.styleFrom(
                                                             side: const BorderSide(color: Colors.amberAccent, width: 1),
                                                             foregroundColor: Colors.amberAccent,
                                                             visualDensity: VisualDensity.compact,
                                                             padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                             shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                           ),
                                                           icon: const Icon(Icons.undo, size: 13),
                                                           label: const Text('Reverter', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10)),
                                                           onPressed: () => _alternarStatusFaturado(s),
                                                         )
                                                       else if (plano != null && (plano.numeroNota.trim().isNotEmpty || plano.notaIdApi.trim().isNotEmpty) && !plano.parcelas.any((p) => p.linhaDigitavel.trim().isNotEmpty || p.nossoNumero.trim().isNotEmpty))
                                                         OutlinedButton.icon(
                                                           style: OutlinedButton.styleFrom(
                                                             side: const BorderSide(color: Colors.orangeAccent, width: 1),
                                                             foregroundColor: Colors.orangeAccent,
                                                             visualDensity: VisualDensity.compact,
                                                             padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                             shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                           ),
                                                           icon: const Icon(Icons.account_balance_rounded, size: 13),
                                                           label: const Text('Emitir Boleto', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10)),
                                                           onPressed: () => _modalFaturarComCobranca(s),
                                                         )
                                                       else if (!(plano != null && (plano.numeroNota.trim().isNotEmpty || plano.notaIdApi.trim().isNotEmpty || plano.parcelas.any((p) => p.linhaDigitavel.trim().isNotEmpty || p.nossoNumero.trim().isNotEmpty))))
                                                         OutlinedButton.icon(
                                                           style: OutlinedButton.styleFrom(
                                                             side: const BorderSide(color: corVerdeWhats, width: 1),
                                                             foregroundColor: corVerdeWhats,
                                                             visualDensity: VisualDensity.compact,
                                                             padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                             shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                                                           ),
                                                           icon: const Icon(Icons.check_circle, size: 13),
                                                           label: const Text('Faturar', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 10)),
                                                           onPressed: () => _alternarStatusFaturado(s),
                                                         ),
                                                     ],
                                                    const SizedBox(width: 6),
                                                    Container(
                                                      height: 26,
                                                      width: 26,
                                                      decoration: BoxDecoration(
                                                        borderRadius: BorderRadius.circular(6),
                                                        border: Border.all(color: Colors.redAccent.withOpacity(0.5), width: 1),
                                                      ),
                                                      child: IconButton(
                                                        padding: EdgeInsets.zero,
                                                        icon: const Icon(Icons.delete_outline, color: Colors.redAccent, size: 15),
                                                        tooltip: 'Excluir',
                                                        onPressed: () => _confirmarExclusaoServico(s['id'], s),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  }),
                              ],
                            ),
                          ),
                        ),
                      ],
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
}
// ============================================================================
// TELA DEDICADA: CANCELAMENTO DE NF & EDIÇÃO / CANCELAMENTO DE BOLETOS
// ============================================================================
class TelaCancelamentosFiscaisBancarios extends StatefulWidget {
  final UsuarioApp? usuarioLogado;
  final Map<String, dynamic>? servicoInicial;
  final String? filtroNumeroOS;
  final String? filtroNumeroNota;
  final int abaInicial;

  const TelaCancelamentosFiscaisBancarios({
    super.key,
    this.usuarioLogado,
    this.servicoInicial,
    this.filtroNumeroOS,
    this.filtroNumeroNota,
    this.abaInicial = 0,
  });

  @override
  State<TelaCancelamentosFiscaisBancarios> createState() => _TelaCancelamentosFiscaisBancariosState();
}

class _TelaCancelamentosFiscaisBancariosState extends State<TelaCancelamentosFiscaisBancarios> {
  int _abaIdx = 0; // 0 = Cancelamento de NF | 1 = Edição / Cancelamento de Boleto
  String _busca = '';
  bool _carregando = true;
  bool _processando = false;
  bool _sincronizandoSicredi = false;
  List<Map<String, dynamic>> _servicos = [];

  bool get _modoEspecifico =>
      widget.servicoInicial != null ||
      (widget.filtroNumeroOS ?? '').trim().isNotEmpty ||
      (widget.filtroNumeroNota ?? '').trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _abaIdx = widget.abaInicial;
    _carregarDados(recuperarSicredi: true);
  }

  Future<void> _recuperarBoletosFaltantesSicredi(List<Map<String, dynamic>> lista) async {
    try {
      final cfg = await ServicoFiscalBancario.carregarConfig();
      if (!cfg.temSicredi) return;
      if (mounted) setState(() => _sincronizandoSicredi = true);

      for (final s in lista) {
        final pl = CobrancaHelper.extrairPlano((s['descricao'] ?? '').toString());
        if (pl == null) continue;

        final bool temNF = pl.numeroNota.trim().isNotEmpty || pl.notaIdApi.trim().isNotEmpty;
        final bool faltaBoletoSalvo = pl.parcelas.isEmpty ||
            pl.parcelas.any((p) => !p.paga && p.nossoNumero.trim().isEmpty);
        if (!temNF && pl.formaPagamento != 'Boleto Parcelado') continue;
        if (!faltaBoletoSalvo) continue;

        final osNum = _extrairOS(s);
        // Resolve numero real da NF na Notaas caso esteja salvo como UUID
        if (pl.numeroNota.trim().length >= 25 && pl.numeroNota.contains('-') && cfg.temApiFiscal) {
          try {
            final recs = await ServicoFiscalBancario.listarNotasRecentesNotaas(cfg);
            for (final n in recs) {
              if ((n['id'] ?? '').toString() == pl.notaIdApi.trim() || (n['id'] ?? '').toString() == pl.numeroNota.trim()) {
                final numR = (n['numero'] ?? '').toString().trim();
                if (numR.isNotEmpty && numR.length < 20) {
                  pl.numeroNota = numR;
                  if (pl.notaIdApi.isEmpty) pl.notaIdApi = (n['id'] ?? '').toString();
                  if (pl.notaPdfUrl.isEmpty) pl.notaPdfUrl = (n['pdfUrl'] ?? '').toString();
                  if (pl.notaXmlUrl.isEmpty) pl.notaXmlUrl = (n['xmlUrl'] ?? '').toString();
                }
                break;
              }
            }
          } catch (_) {}
        }

        final achados = await ServicoFiscalBancario.recuperarBoletosOSNoSicredi(
          cfg: cfg,
          numeroNota: pl.numeroNota,
          numeroOS: osNum,
          maxParcelas: pl.parcelas.isNotEmpty ? pl.parcelas.length : 3,
        );
        if (achados.isEmpty) continue;

        bool alterou = false;
        for (int idx = 0; idx < achados.length; idx++) {
          final b = achados[idx];
          final nn = (b['nossoNumero'] ?? '').toString().trim();
          final ld = (b['linhaDigitavel'] ?? '').toString().trim();
          final qr = (b['qrCode'] ?? '').toString().trim();
          final vencBr = (b['vencimentoBr'] ?? '').toString().trim();
          final valNom = (b['valorNominal'] is num) ? (b['valorNominal'] as num).toDouble() : 0.0;
          final bool pago = b['pago'] == true;

          if (idx < pl.parcelas.length) {
            final p = pl.parcelas[idx];
            if (p.nossoNumero.trim().isEmpty && nn.isNotEmpty) {
              p.nossoNumero = nn;
              alterou = true;
            }
            if (p.linhaDigitavel.trim().isEmpty && ld.isNotEmpty) {
              p.linhaDigitavel = ld;
              alterou = true;
            }
            if (p.qrCodePix.trim().isEmpty && qr.isNotEmpty) {
              p.qrCodePix = qr;
              alterou = true;
            }
            if (p.vencimento.trim().isEmpty && vencBr.isNotEmpty) {
              p.vencimento = vencBr;
              alterou = true;
            }
            if (pago && !p.paga) {
              p.paga = true;
              p.obsBaixa = 'Baixa Confirmada Sicredi API';
              alterou = true;
            }
          } else {
            pl.parcelas.add(ParcelaCobranca(
              numero: idx + 1,
              valor: valNom > 0 ? valNom : pl.valorTotal,
              vencimento: vencBr.isNotEmpty ? vencBr : DateFormat('dd/MM/yyyy').format(DateTime.now().add(const Duration(days: 7))),
              paga: pago,
              linhaDigitavel: ld,
              qrCodePix: qr,
              nossoNumero: nn,
              origemBoleto: 'API_SICREDI',
              seuNumero: (b['seuNumero'] ?? '').toString(),
            ));
            alterou = true;
          }
        }

        if (alterou) {
          final novaDesc = CobrancaHelper.injetarPlano((s['descricao'] ?? '').toString(), pl);
          s['descricao'] = novaDesc;
          final idStr = (s['id'] ?? '').toString();
          if (!idStr.startsWith('os_') && s['id'] != null) {
            try {
              final idReal = int.tryParse(idStr) ?? s['id'];
              await supabase.from('servicos').update({'descricao': novaDesc}).eq('id', idReal).timeout(const Duration(seconds: 5));
            } catch (_) {}
          }
        }
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _sincronizandoSicredi = false);
    }
  }

  Future<void> _carregarDados({bool recuperarSicredi = false}) async {
    setState(() => _carregando = true);
    List<Map<String, dynamic>> carregados = [];
    try {
      if (_modoEspecifico && widget.servicoInicial != null) {
        final alvo = Map<String, dynamic>.from(widget.servicoInicial!);
        final idStr = (alvo['id'] ?? '').toString();
        if (!idStr.startsWith('os_') && alvo['id'] != null) {
          try {
            final idReal = int.tryParse(idStr) ?? alvo['id'];
            final fresco = await supabase.from('servicos').select().eq('id', idReal).maybeSingle().timeout(const Duration(seconds: 6));
            if (fresco != null) {
              carregados = [Map<String, dynamic>.from(fresco)];
            }
          } catch (_) {}
        }
        if (carregados.isEmpty) carregados = [alvo];
      } else {
        final res = await supabase.from('servicos').select().order('id', ascending: false).limit(150).timeout(const Duration(seconds: 8));
        carregados = List<Map<String, dynamic>>.from(res as List);
      }
    } catch (_) {
      if (_modoEspecifico && widget.servicoInicial != null) {
        carregados = [Map<String, dynamic>.from(widget.servicoInicial!)];
      } else {
        carregados = await ServicoLicencaBugs.lerCacheTabelaLocal('servicos');
      }
    }

    if (mounted) {
      setState(() {
        _servicos = carregados;
        _carregando = false;
      });
    }

    if (recuperarSicredi && carregados.isNotEmpty) {
      await _recuperarBoletosFaltantesSicredi(carregados);
      if (mounted) setState(() {});
    }
  }

  String _extrairOS(Map<String, dynamic> s) {
    final d = (s['numero_os'] ?? '').toString().trim();
    if (d.isNotEmpty) return d;
    final m = RegExp(r'\[?(?:OS|O\.S\.)[-\s#]*(\d+)[^\]]*\]?', caseSensitive: false).firstMatch((s['descricao'] ?? '').toString());
    return m != null ? (m.group(1) ?? '') : '';
  }

  bool _bateComFiltroEspecifico(Map<String, dynamic> s, PlanoCobranca pl) {
    if (!_modoEspecifico) return true;
    if (widget.servicoInicial != null && s['id'] != null && widget.servicoInicial!['id'] != null) {
      if (s['id'].toString() == widget.servicoInicial!['id'].toString()) return true;
    }
    final osFiltro = (widget.filtroNumeroOS ?? '').replaceAll(RegExp(r'[^0-9]'), '').trim();
    final osItem = _extrairOS(s).replaceAll(RegExp(r'[^0-9]'), '').trim();
    if (osFiltro.isNotEmpty && osItem.isNotEmpty && osFiltro == osItem) return true;

    final nfFiltro = (widget.filtroNumeroNota ?? '').trim();
    if (nfFiltro.isNotEmpty && (pl.numeroNota.trim() == nfFiltro || pl.notaIdApi.trim() == nfFiltro)) return true;

    return false;
  }

    Future<void> _dialogCancelarNF(Map<String, dynamic>? servico, PlanoCobranca? plano) async {
    final cfg = await ServicoFiscalBancario.carregarConfig();
    final idCtrl = TextEditingController(text: plano?.notaIdApi ?? '');
    final motivoCtrl = TextEditingController(text: 'Erro nos dados da emissao original');
    int codMotivo = 1;

    if (!mounted) return;
    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          backgroundColor: corCardFundo,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Colors.redAccent)),
          title: const Row(
            children: [
              Icon(Icons.cancel_rounded, color: Colors.redAccent, size: 22),
              SizedBox(width: 8),
              Expanded(child: Text('Cancelar NFS-e na Receita', style: TextStyle(color: Colors.redAccent, fontSize: 15, fontWeight: FontWeight.bold))),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (servico != null) ...[
                  Text('Cliente: ${servico['cliente'] ?? ''}', style: const TextStyle(color: corTextoClaro, fontWeight: FontWeight.bold, fontSize: 13)),
                  if (plano != null && plano.numeroNota.isNotEmpty)
                    Text('Nota Fiscal Nº: ${plano.numeroNota}', style: const TextStyle(color: Colors.amberAccent, fontWeight: FontWeight.bold, fontSize: 12)),
                  const SizedBox(height: 10),
                ],
                TextField(
                  controller: idCtrl,
                  decoration: const InputDecoration(labelText: 'ID da Nota na Notaas (UUID) *', isDense: true),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  value: codMotivo,
                  dropdownColor: const Color(0xFF142030),
                  decoration: const InputDecoration(labelText: 'Motivo Legal do Cancelamento', isDense: true),
                  items: const [
                    DropdownMenuItem(value: 1, child: Text('1 - Erro na emissão', style: TextStyle(fontSize: 12, color: corTextoClaro))),
                    DropdownMenuItem(value: 2, child: Text('2 - Serviço não prestado', style: TextStyle(fontSize: 12, color: corTextoClaro))),
                    DropdownMenuItem(value: 9, child: Text('9 - Outros', style: TextStyle(fontSize: 12, color: corTextoClaro))),
                  ],
                  onChanged: (v) => setD(() => codMotivo = v ?? 1),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: motivoCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Justificativa (obrigatória)', isDense: true),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Voltar', style: TextStyle(color: Colors.grey))),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
              icon: const Icon(Icons.delete_forever_rounded, size: 16),
              label: const Text('Confirmar Cancelamento', style: TextStyle(fontWeight: FontWeight.bold)),
              onPressed: () async {
                if (idCtrl.text.trim().isEmpty) return;
                Navigator.pop(ctx);
                setState(() => _processando = true);
                final ret = await ServicoFiscalBancario.cancelarNFSeNacionalOficial(
                  cfg: cfg,
                  invoiceId: idCtrl.text.trim(),
                  codigoMotivo: codMotivo,
                  motivo: motivoCtrl.text.trim(),
                );
                if (ret.sucesso && servico != null && plano != null) {
                  plano.numeroNota = '';
                  plano.notaIdApi = '';
                  plano.notaPdfUrl = '';
                  plano.notaXmlUrl = '';
                  final novaDesc = CobrancaHelper.injetarPlano((servico['descricao'] ?? '').toString(), plano);
                  try {
                    await supabase.from('servicos').update({'descricao': novaDesc}).eq('id', servico['id']).timeout(const Duration(seconds: 6));
                  } catch (_) {}
                  await _carregarDados();
                }
                if (mounted) {
                  setState(() => _processando = false);
                  showDialog(
                    context: context,
                    builder: (rCtx) => AlertDialog(
                      backgroundColor: corCardFundo,
                      title: Text(ret.sucesso ? '✅ NFS-e Cancelada' : '⚠️ Retorno Notaas', style: TextStyle(color: ret.sucesso ? corVerdeWhats : Colors.orangeAccent, fontSize: 15, fontWeight: FontWeight.bold)),
                      content: SelectableText(ret.mensagem, style: const TextStyle(color: corTextoClaro, fontSize: 12.5)),
                      actions: [TextButton(onPressed: () => Navigator.pop(rCtx), child: const Text('OK'))],
                    ),
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _dialogAlterarVencimentoBoleto(Map<String, dynamic> servico, PlanoCobranca plano, ParcelaCobranca p) async {
    DateTime novaData = DateTime.now().add(const Duration(days: 7));
    try {
      novaData = DateFormat('dd/MM/yyyy').parseStrict(p.vencimento);
    } catch (_) {}
    final picked = await showDatePicker(
      context: context,
      initialDate: novaData.isBefore(DateTime.now()) ? DateTime.now().add(const Duration(days: 1)) : novaData,
      firstDate: DateTime.now(),
      lastDate: DateTime(2035),
      builder: (c, w) => Theme(data: ThemeData.dark().copyWith(colorScheme: const ColorScheme.dark(primary: Colors.orangeAccent, onPrimary: Colors.black, surface: corCardFundo)), child: w!),
    );
    if (picked == null || !mounted) return;

    final cfg = await ServicoFiscalBancario.carregarConfig();
    final dataIso = DateFormat('yyyy-MM-dd').format(picked);
    final dataBr = DateFormat('dd/MM/yyyy').format(picked);

    setState(() => _processando = true);
    final ret = await ServicoFiscalBancario.alterarVencimentoBoletoSicredi(
      cfg: cfg,
      nossoNumero: p.nossoNumero,
      novaDataIso: dataIso,
    );
    if (ret.sucesso) {
      p.vencimento = dataBr;
      final novaDesc = CobrancaHelper.injetarPlano((servico['descricao'] ?? '').toString(), plano);
      try {
        await supabase.from('servicos').update({'descricao': novaDesc}).eq('id', servico['id']).timeout(const Duration(seconds: 6));
      } catch (_) {}
      await _carregarDados();
    }
    if (mounted) {
      setState(() => _processando = false);
      showDialog(
        context: context,
        builder: (rCtx) => AlertDialog(
          backgroundColor: corCardFundo,
          title: Text(ret.sucesso ? '✅ Vencimento Atualizado' : '⚠️ Retorno Sicredi', style: TextStyle(color: ret.sucesso ? corVerdeWhats : Colors.orangeAccent, fontSize: 15, fontWeight: FontWeight.bold)),
          content: SelectableText(ret.sucesso ? 'Novo vencimento ($dataBr) registrado no Sicredi com sucesso!' : ret.mensagem, style: const TextStyle(color: corTextoClaro, fontSize: 12.5)),
          actions: [TextButton(onPressed: () => Navigator.pop(rCtx), child: const Text('OK'))],
        ),
      );
    }
  }

  Future<void> _dialogBaixarCancelarBoleto(Map<String, dynamic> servico, PlanoCobranca plano, ParcelaCobranca p) async {
    final conf = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Colors.redAccent)),
        title: const Text('Cancelar / Baixar Boleto no Sicredi?', style: TextStyle(color: Colors.redAccent, fontSize: 15, fontWeight: FontWeight.bold)),
        content: Text('Confirma o pedido de BAIXA definitiva do boleto Nosso Número ${p.nossoNumero} (${servico['cliente']}) no banco Sicredi?', style: const TextStyle(color: corTextoClaro, fontSize: 12.5)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Voltar', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sim, Baixar Boleto'),
          ),
        ],
      ),
    );
    if (conf != true || !mounted) return;

    final cfg = await ServicoFiscalBancario.carregarConfig();
    setState(() => _processando = true);
    final ret = await ServicoFiscalBancario.baixarCancelarBoletoSicredi(cfg: cfg, nossoNumero: p.nossoNumero);
    if (ret.sucesso) {
      p.linhaDigitavel = '';
      p.qrCodePix = '';
      p.nossoNumero = '';
      final novaDesc = CobrancaHelper.injetarPlano((servico['descricao'] ?? '').toString(), plano);
      try {
        await supabase.from('servicos').update({'descricao': novaDesc}).eq('id', servico['id']).timeout(const Duration(seconds: 6));
      } catch (_) {}
      await _carregarDados();
    }
    if (mounted) {
      setState(() => _processando = false);
      showDialog(
        context: context,
        builder: (rCtx) => AlertDialog(
          backgroundColor: corCardFundo,
          title: Text(ret.sucesso ? '✅ Boleto Cancelado/Baixado' : '⚠️ Retorno Sicredi', style: TextStyle(color: ret.sucesso ? corVerdeWhats : Colors.orangeAccent, fontSize: 15, fontWeight: FontWeight.bold)),
          content: SelectableText(ret.mensagem, style: const TextStyle(color: corTextoClaro, fontSize: 12.5)),
          actions: [TextButton(onPressed: () => Navigator.pop(rCtx), child: const Text('OK'))],
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final moeda = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    final listaNFs = <Map<String, dynamic>>[];
    final listaBoletos = <Map<String, dynamic>>[];

    for (final s in _servicos) {
      final pl = CobrancaHelper.extrairPlano((s['descricao'] ?? '').toString());
      if (pl == null) continue;
      if (!_bateComFiltroEspecifico(s, pl)) continue;

      final cli = (s['cliente'] ?? '').toString().toLowerCase();
      final os = _extrairOS(s).toLowerCase();
      if (_busca.isNotEmpty && !cli.contains(_busca) && !os.contains(_busca) && !pl.numeroNota.toLowerCase().contains(_busca)) {
        continue;
      }
      if (pl.numeroNota.isNotEmpty || pl.notaIdApi.isNotEmpty) {
        listaNFs.add({'s': s, 'p': pl});
      }
      for (final parc in pl.parcelas) {
        if (!parc.paga && (parc.nossoNumero.isNotEmpty || parc.linhaDigitavel.isNotEmpty)) {
          listaBoletos.add({'s': s, 'p': pl, 'parc': parc});
        }
      }
    }

    final String tituloTela = _modoEspecifico
        ? 'NF & Boleto • O.S. #${(widget.filtroNumeroOS ?? "").isNotEmpty ? widget.filtroNumeroOS : _extrairOS(widget.servicoInicial ?? const <String, dynamic>{})}'
        : 'Cancelamentos NF & Boletos';

    return Scaffold(
      backgroundColor: corFundoApp,
      appBar: AppBar(
        backgroundColor: corCardFundo,
        title: Text(tituloTela, style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.bold)),
        leading: IconButton(icon: const Icon(Icons.arrow_back_ios_new, color: corCianoEletrico, size: 18), onPressed: () => Navigator.pop(context)),
        actions: [
          IconButton(
            tooltip: 'Sincronizar NFs e Boletos na API Sicredi',
            icon: _sincronizandoSicredi
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.orangeAccent, strokeWidth: 2))
                : const Icon(Icons.sync_rounded, color: corCianoEletrico),
            onPressed: _sincronizandoSicredi ? null : () => _carregarDados(recuperarSicredi: true),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_sincronizandoSicredi)
            Container(
              width: double.infinity,
              color: Colors.orangeAccent.withOpacity(0.15),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              child: const Text(
                '🔎 Consultando API Sicredi para sincronizar boletos vinculados às NFs...',
                style: TextStyle(color: Colors.orangeAccent, fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ),
          if (_processando) const LinearProgressIndicator(color: Colors.redAccent),
          // 2 BOTÕES SUPERIORES DE SELEÇÃO
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _abaIdx == 0 ? Colors.redAccent : const Color(0xFF142030),
                      foregroundColor: _abaIdx == 0 ? Colors.white : Colors.white70,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: _abaIdx == 0 ? Colors.redAccent : Colors.white12)),
                    ),
                    icon: const Icon(Icons.receipt_long_rounded, size: 17),
                    label: Text('Cancelamento NF (${listaNFs.length})', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                    onPressed: () => setState(() => _abaIdx = 0),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _abaIdx == 1 ? Colors.orangeAccent : const Color(0xFF142030),
                      foregroundColor: _abaIdx == 1 ? Colors.black : Colors.white70,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: _abaIdx == 1 ? Colors.orangeAccent : Colors.white12)),
                    ),
                    icon: const Icon(Icons.account_balance_rounded, size: 17),
                    label: Text('Editar / Cancelar Boleto (${listaBoletos.length})', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                    onPressed: () => setState(() => _abaIdx = 1),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              decoration: const InputDecoration(hintText: 'Filtrar por cliente, O.S. ou Nº da NF...', prefixIcon: Icon(Icons.search, color: corCianoEletrico, size: 18), isDense: true),
              onChanged: (v) => setState(() => _busca = v.trim().toLowerCase()),
            ),
          ),
          if (_abaIdx == 0 && !_modoEspecifico)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.redAccent), foregroundColor: Colors.redAccent),
                  icon: const Icon(Icons.add_circle_outline, size: 16),
                  label: const Text('Cancelar Nota Informando o ID Manualmente', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                  onPressed: () => _dialogCancelarNF(null, null),
                ),
              ),
            ),
          const SizedBox(height: 8),
          Expanded(
            child: _carregando
                ? const Center(child: CircularProgressIndicator(color: corCianoEletrico))
                : (_abaIdx == 0
                    ? (listaNFs.isEmpty
                        ? const Center(child: Text('Nenhuma Nota Fiscal emitida encontrada.', style: TextStyle(color: Colors.grey)))
                        : ListView.builder(
                            padding: const EdgeInsets.all(12),
                            itemCount: listaNFs.length,
                            itemBuilder: (_, idx) {
                              final item = listaNFs[idx];
                              final s = item['s'] as Map<String, dynamic>;
                              final pl = item['p'] as PlanoCobranca;
                              final os = _extrairOS(s);
                              return Card(
                                margin: const EdgeInsets.only(bottom: 8),
                                child: ListTile(
                                  title: Text('${s['cliente'] ?? ''}', style: const TextStyle(color: corTextoClaro, fontWeight: FontWeight.bold, fontSize: 13.5)),
                                  subtitle: Text('NF Nº ${pl.numeroNota.isNotEmpty ? pl.numeroNota : pl.notaIdApi} • ${os.isNotEmpty ? 'O.S. #$os • ' : ''}${moeda.format(pl.valorTotal)}', style: const TextStyle(color: Colors.amberAccent, fontSize: 11.5)),
                                  trailing: ElevatedButton(
                                    style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white, visualDensity: VisualDensity.compact),
                                    child: const Text('Cancelar NF', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                    onPressed: () => _dialogCancelarNF(s, pl),
                                  ),
                                ),
                              );
                            },
                          ))
                    : (listaBoletos.isEmpty
                        ? const Center(child: Text('Nenhum Boleto Sicredi em aberto encontrado.', style: TextStyle(color: Colors.grey)))
                        : ListView.builder(
                            padding: const EdgeInsets.all(12),
                            itemCount: listaBoletos.length,
                            itemBuilder: (_, idx) {
                              final item = listaBoletos[idx];
                              final s = item['s'] as Map<String, dynamic>;
                              final pl = item['p'] as PlanoCobranca;
                              final parc = item['parc'] as ParcelaCobranca;
                              final os = _extrairOS(s);
                              return Card(
                                margin: const EdgeInsets.only(bottom: 8),
                                child: Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('${s['cliente'] ?? ''} ${os.isNotEmpty ? "(#$os)" : ""}', style: const TextStyle(color: corTextoClaro, fontWeight: FontWeight.bold, fontSize: 13.5)),
                                      const SizedBox(height: 3),
                                      Text('Parcela ${parc.numero}/${pl.totalParcelas} • Valor: ${moeda.format(parc.valor)} • Vencimento: ${parc.vencimento}', style: const TextStyle(color: Colors.orangeAccent, fontSize: 11.5, fontWeight: FontWeight.bold)),
                                      if (parc.nossoNumero.isNotEmpty) Text('Nosso Número Sicredi: ${parc.nossoNumero}', style: const TextStyle(color: corCianoSuave, fontSize: 11)),
                                      const SizedBox(height: 8),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: OutlinedButton.icon(
                                              style: OutlinedButton.styleFrom(side: const BorderSide(color: Colors.orangeAccent), foregroundColor: Colors.orangeAccent, visualDensity: VisualDensity.compact),
                                              icon: const Icon(Icons.calendar_month_rounded, size: 14),
                                              label: const Text('Alterar Vencimento', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                              onPressed: parc.nossoNumero.isNotEmpty ? () => _dialogAlterarVencimentoBoleto(s, pl, parc) : null,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: ElevatedButton.icon(
                                              style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white, visualDensity: VisualDensity.compact),
                                              icon: const Icon(Icons.cancel_rounded, size: 14),
                                              label: const Text('Cancelar Boleto', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                              onPressed: parc.nossoNumero.isNotEmpty ? () => _dialogBaixarCancelarBoleto(s, pl, parc) : null,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ))),
          ),
        ],
      ),
    );
  }
}