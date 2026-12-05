import 'dart:convert';
import 'universal_io.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'app_base.dart';
import 'models/os_model.dart';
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
  String linhaDigitavel; // Linha digitavel Boleto Sicredi / Pix

  ParcelaCobranca({
    required this.numero,
    required this.valor,
    required this.vencimento,
    this.paga = false,
    this.dataBaixa = '',
    this.obsBaixa = '',
    this.linhaDigitavel = '',
  });

  Map<String, dynamic> toMap() => {
        'numero': numero,
        'valor': valor,
        'vencimento': vencimento,
        'paga': paga,
        'data_baixa': dataBaixa,
        'obs_baixa': obsBaixa,
        'linha_digitavel': linhaDigitavel,
      };

  factory ParcelaCobranca.fromMap(Map<String, dynamic> m) => ParcelaCobranca(
        numero: (m['numero'] is num) ? (m['numero'] as num).toInt() : 1,
        valor: (m['valor'] is num) ? (m['valor'] as num).toDouble() : 0.0,
        vencimento: (m['vencimento'] ?? '').toString(),
        paga: m['paga'] == true,
        dataBaixa: (m['data_baixa'] ?? '').toString(),
        obsBaixa: (m['obs_baixa'] ?? '').toString(),
        linhaDigitavel: (m['linha_digitavel'] ?? '').toString(),
      );
}

class PlanoCobranca {
  String tipoDoc; // Recibo | Nota Fiscal
  String numeroNota;
  String formaPagamento; // À Vista | Boleto Parcelado
  double valorTotal;
  double valorEntrada;
  String cpfCnpj;
  String emailCliente;
  List<ParcelaCobranca> parcelas;

  PlanoCobranca({
    required this.tipoDoc,
    this.numeroNota = '',
    required this.formaPagamento,
    required this.valorTotal,
    this.valorEntrada = 0.0,
    this.cpfCnpj = '',
    this.emailCliente = '',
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
        parcelas: (m['parcelas'] is List)
            ? (m['parcelas'] as List).map((e) => ParcelaCobranca.fromMap(Map<String, dynamic>.from(e))).toList()
            : [],
      );
}

class CobrancaHelper {
  static final RegExp _regFin = RegExp(r'\[FIN_JSON\](.*?)\[/FIN_JSON\]', dotAll: true);

  static String descricaoLimpa(String descricao) {
    return descricao.replaceAll(_regFin, '').trim();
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

  static List<ParcelaCobranca> gerarParcelas({
    required double valorAParcelar,
    required int qtdParcelas,
    required DateTime primeiroVencimento,
    required int intervaloDias,
  }) {
    final int qtd = qtdParcelas < 1 ? 1 : qtdParcelas;
    final int intervalo = intervaloDias < 1 ? 1 : (intervaloDias > 30 ? 30 : intervaloDias);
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
    final descBruta = descricaoLimpa((servico['descricao'] ?? '').toString());
    final itensFormatados = descBruta.replaceAll(' | ', '; ');

    final sb = StringBuffer();
    sb.writeln('SERVICOS PRESTADOS: $itensFormatados.');
    sb.writeln('VALOR TOTAL: ${moeda.format(valorTotal)}.');

    if (formaPagamento == 'À Vista') {
      if (recebidoNaHora) {
        sb.writeln('CONDICAO DE PAGAMENTO: A Vista (Quitado na emissao).');
      } else {
        sb.writeln('CONDICAO DE PAGAMENTO: A Vista / Boleto Sicredi - Vencimento em $vencAVistaStr (${moeda.format(valorTotal)}).');
      }
    } else {
      final resumoParc = parcelas.map((p) => '${p.numero}/${parcelas.length}: ${moeda.format(p.valor)} (Venc. ${p.vencimento})').join(' | ');
      if (valorEntrada > 0) {
        sb.writeln('CONDICAO DE PAGAMENTO: Entrada de ${moeda.format(valorEntrada)} + Boleto Sicredi em ${parcelas.length}x -> $resumoParc.');
      } else {
        sb.writeln('CONDICAO DE PAGAMENTO: Boleto Sicredi Parcelado em ${parcelas.length}x -> $resumoParc.');
      }
    }
    return sb.toString().trim();
  }
}
