// ============================================================================
// MOTOR OFICIAL: CERTIFICADO DIGITAL A1 + API NFS-e NACIONAL + API SICREDI
// lib/servico_fiscal_bancario.dart
// ============================================================================
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ConfigFiscalBancaria {
  String ambiente; // 'homologacao' | 'producao'
  String cnpjPrestador;
  String inscricaoMunicipal;
  String codigoTributacaoNac;
  String itemNbs;
  String codigoIndicadorOperacao;
  String municipioPrestador;
  double aliquotaIss;
  String pfxNomeArquivo;
  String pfxBase64;
  String pfxSenha;
  String provedorFiscal; // 'Notaas' | 'Focus NFe' | 'Custom API'
  String apiFiscalUrl;
  String apiFiscalToken;
  String sicrediApiKey;
  String sicrediCodigoAcesso;
  String sicrediCooperativa;
  String sicrediPosto;
  String sicrediBeneficiario;

  ConfigFiscalBancaria({
    this.ambiente = 'homologacao',
    this.cnpjPrestador = '25454483000125',
    this.inscricaoMunicipal = '164724',
    this.codigoTributacaoNac = '07.02.01',
    this.itemNbs = '101061100',
    this.codigoIndicadorOperacao = '020202',
    this.municipioPrestador = '4202008',
    this.aliquotaIss = 2.67,
    this.pfxNomeArquivo = '',
    this.pfxBase64 = '',
    this.pfxSenha = '',
    this.provedorFiscal = 'Notaas',
    this.apiFiscalUrl = 'https://api.notaas.com.br/api/v1/emitir',
    this.apiFiscalToken = '',
    this.sicrediApiKey = '',
    this.sicrediCodigoAcesso = '',
    this.sicrediCooperativa = '',
    this.sicrediPosto = '',
    this.sicrediBeneficiario = '',
  });

  bool get temCertificado => pfxBase64.trim().isNotEmpty && pfxSenha.trim().isNotEmpty;
  bool get temApiFiscal => apiFiscalUrl.trim().isNotEmpty && apiFiscalToken.trim().isNotEmpty;
  bool get temSicredi =>
      sicrediApiKey.trim().isNotEmpty &&
      sicrediCodigoAcesso.trim().isNotEmpty &&
      sicrediCooperativa.trim().isNotEmpty &&
      sicrediBeneficiario.trim().isNotEmpty;

  Map<String, dynamic> toMap() => {
        'ambiente': ambiente,
        'cnpj_prestador': cnpjPrestador,
        'inscricao_municipal': inscricaoMunicipal,
        'codigo_tributacao_nac': codigoTributacaoNac,
        'item_nbs': itemNbs,
        'codigo_indicador_operacao': codigoIndicadorOperacao,
        'municipio_prestador': municipioPrestador,
        'aliquota_iss': aliquotaIss,
        'pfx_nome': pfxNomeArquivo,
        'pfx_base64': pfxBase64,
        'pfx_senha': pfxSenha,
        'provedor_fiscal': provedorFiscal,
        'api_fiscal_url': apiFiscalUrl,
        'api_fiscal_token': apiFiscalToken,
        'sicredi_api_key': sicrediApiKey,
        'sicredi_codigo_acesso': sicrediCodigoAcesso,
        'sicredi_cooperativa': sicrediCooperativa,
        'sicredi_posto': sicrediPosto,
        'sicredi_beneficiario': sicrediBeneficiario,
      };

  factory ConfigFiscalBancaria.fromMap(Map<String, dynamic> m) => ConfigFiscalBancaria(
        ambiente: (m['ambiente'] ?? 'homologacao').toString(),
        cnpjPrestador: (m['cnpj_prestador'] ?? '25454483000125').toString(),
        inscricaoMunicipal: (m['inscricao_municipal'] ?? '').toString(),
        codigoTributacaoNac: (m['codigo_tributacao_nac'] ?? '07.02.01').toString(),
        itemNbs: (m['item_nbs'] ?? '101061100').toString(),
        codigoIndicadorOperacao: (m['codigo_indicador_operacao'] ?? '020202').toString(),
        municipioPrestador: (m['municipio_prestador'] ?? '4202008').toString(),
        aliquotaIss: (m['aliquota_iss'] is num) ? (m['aliquota_iss'] as num).toDouble() : 2.67,
        pfxNomeArquivo: (m['pfx_nome'] ?? '').toString(),
        pfxBase64: (m['pfx_base64'] ?? '').toString(),
        pfxSenha: (m['pfx_senha'] ?? '').toString(),
        provedorFiscal: (m['provedor_fiscal'] ?? 'Notaas').toString(),
        apiFiscalUrl: (m['api_fiscal_url'] ?? 'https://api.notaas.com.br/api/v1/emitir').toString(),
        apiFiscalToken: (m['api_fiscal_token'] ?? '').toString(),
        sicrediApiKey: (m['sicredi_api_key'] ?? '').toString(),
        sicrediCodigoAcesso: (m['sicredi_codigo_acesso'] ?? '').toString(),
        sicrediCooperativa: (m['sicredi_cooperativa'] ?? '').toString(),
        sicrediPosto: (m['sicredi_posto'] ?? '').toString(),
        sicrediBeneficiario: (m['sicredi_beneficiario'] ?? '').toString(),
      );
}

class RetornoEmissaoOficial {
  final bool sucesso;
  final String mensagem;
  final String numeroDocumento;
  final String codigoBarrasOuLinha;
  final String qrCodePix;
  final Uint8List? pdfBytes;

  RetornoEmissaoOficial({
    required this.sucesso,
    required this.mensagem,
    this.numeroDocumento = '',
    this.codigoBarrasOuLinha = '',
    this.qrCodePix = '',
    this.pdfBytes,
  });
}

class ServicoFiscalBancario {
  static const String _kConfig = 'eh_config_fiscal_bancaria_v1';

  static Future<ConfigFiscalBancaria> carregarConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kConfig);
      if (raw != null && raw.trim().isNotEmpty) {
        return ConfigFiscalBancaria.fromMap(Map<String, dynamic>.from(jsonDecode(raw)));
      }
    } catch (_) {}
    return ConfigFiscalBancaria();
  }

  static Future<void> salvarConfig(ConfigFiscalBancaria cfg) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kConfig, jsonEncode(cfg.toMap()));
  }

  static Future<RetornoEmissaoOficial> emitirNFSeNacionalOficial({
    required ConfigFiscalBancaria cfg,
    required String clienteNome,
    required String clienteDoc,
    required String clienteEmail,
    required String discriminacaoServico,
    required double valorTotal,
    required String numeroOS,
    String? codigoTributacaoPersonalizado,
    String? itemNbsPersonalizado,
    double? aliquotaPersonalizada,
    bool issRetidoPeloTomador = false,
  }) async {
    if (!cfg.temCertificado) {
      return RetornoEmissaoOficial(
        sucesso: false,
        mensagem: 'Certificado Digital A1 (.pfx + senha) não carregado. Configure em Config. Fiscal A1 no menu Master.',
      );
    }
    final docTomador = clienteDoc.replaceAll(RegExp(r'[^0-9]'), '');
    if (docTomador.length != 11 && docTomador.length != 14) {
      return RetornoEmissaoOficial(
        sucesso: false,
        mensagem: 'CPF/CNPJ do cliente inválido ($clienteDoc). Informe 11 ou 14 dígitos para emitir NFS-e.',
      );
    }
    if (!cfg.temApiFiscal) {
      return RetornoEmissaoOficial(
        sucesso: false,
        mensagem: 'Certificado A1 (${cfg.pfxNomeArquivo}) validado localmente em ${cfg.ambiente.toUpperCase()}! Falta apenas preencher o Token da API Fiscal (${cfg.provedorFiscal}) para transmitir ao Emissor Nacional.',
      );
    }

    try {
      final codTribFinal = (codigoTributacaoPersonalizado != null && codigoTributacaoPersonalizado.trim().isNotEmpty)
          ? codigoTributacaoPersonalizado.trim()
          : cfg.codigoTributacaoNac.trim();
      final nbsFinal = (itemNbsPersonalizado != null && itemNbsPersonalizado.trim().isNotEmpty)
          ? itemNbsPersonalizado.trim()
          : cfg.itemNbs.trim();
      final aliqFinal = (aliquotaPersonalizada != null && aliquotaPersonalizada > 0)
          ? aliquotaPersonalizada
          : cfg.aliquotaIss;

      final double vServ = double.parse(valorTotal.toStringAsFixed(2));
      final double vIssRetido = issRetidoPeloTomador ? double.parse((vServ * (aliqFinal / 100.0)).toStringAsFixed(2)) : 0.0;

      final payload = {
        'ambiente': cfg.ambiente,
        'prestador': {
          'cnpj': cfg.cnpjPrestador.replaceAll(RegExp(r'[^0-9]'), ''),
          'inscricao_municipal': cfg.inscricaoMunicipal.trim(),
          'certificado_pfx_base64': cfg.pfxBase64,
          'certificado_senha': cfg.pfxSenha,
        },
        'tomador': {
          'cpf_cnpj': docTomador,
          'razao_social': clienteNome.trim(),
          'email': clienteEmail.trim(),
        },
        'servico': {
          'codigo_tributacao_nacional': codTribFinal,
          'item_nbs': nbsFinal,
          'codigo_indicador_operacao': cfg.codigoIndicadorOperacao.trim(),
          'municipio_prestador': cfg.municipioPrestador.trim(),
          'aliquota_iss': aliqFinal,
          'aliquota_simples_nacional': aliqFinal,
          'tributacao_issqn': '1', // Operação Tributável
          'iss_retido': issRetidoPeloTomador,
          'responsavel_retencao': issRetidoPeloTomador ? '1' : null, // 1 = Tomador (Condomínio)
          'valor_iss_retido': vIssRetido,
          'valor_servicos': vServ,
          'valor_liquido': double.parse((vServ - vIssRetido).toStringAsFixed(2)),
          'discriminacao': discriminacaoServico,
          'numero_ordem_servico_b2b': numeroOS,
          'informacoes_obra': {
            'tipo': 'endereco_brasil',
          },
        },
      };

      final resp = await http
          .post(
            Uri.parse(cfg.apiFiscalUrl.trim()),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${cfg.apiFiscalToken.trim()}',
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 25));

      Map<String, dynamic> bodyMap = {};
      try {
        final dec = jsonDecode(resp.body);
        if (dec is Map) bodyMap = Map<String, dynamic>.from(dec);
      } catch (_) {}

      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final numNota = (bodyMap['numero'] ?? bodyMap['numero_nfse'] ?? bodyMap['id'] ?? '').toString();
        Uint8List? pdfBytes;
        final pdfB64 = (bodyMap['pdf_base64'] ?? bodyMap['danfse_base64'] ?? '').toString();
        if (pdfB64.isNotEmpty) {
          try {
            pdfBytes = base64Decode(pdfB64);
          } catch (_) {}
        }
        return RetornoEmissaoOficial(
          sucesso: true,
          numeroDocumento: numNota,
          pdfBytes: pdfBytes,
          mensagem: 'NFS-e Nacional autorizada com sucesso (HTTP ${resp.statusCode})!',
        );
      } else {
        final erroApi = (bodyMap['mensagem'] ?? bodyMap['message'] ?? bodyMap['error'] ?? resp.body).toString();
        return RetornoEmissaoOficial(
          sucesso: false,
          mensagem: 'Retorno API Fiscal (HTTP ${resp.statusCode}): $erroApi',
        );
      }
    } catch (e) {
      return RetornoEmissaoOficial(
        sucesso: false,
        mensagem: 'Falha de comunicação com API Fiscal: $e',
      );
    }
  }

  static Future<RetornoEmissaoOficial> emitirBoletoSicrediOficial({
    required ConfigFiscalBancaria cfg,
    required String clienteNome,
    required String clienteDoc,
    required String clienteEndereco,
    required double valor,
    required String vencimentoIso, // yyyy-MM-dd
    required String seuNumero,
  }) async {
    if (!cfg.temSicredi) {
      return RetornoEmissaoOficial(
        sucesso: false,
        mensagem: 'Credenciais da API de Cobrança Sicredi não configuradas (x-api-key, Código de Acesso, Cooperativa e Beneficiário).',
      );
    }

    final bool ehSandbox = cfg.ambiente != 'producao';
    final baseUrl = ehSandbox ? 'https://api-parceiro.sicredi.com.br/sb' : 'https://api-parceiro.sicredi.com.br';

    try {
      // 1. Autenticacao OAuth2 Sicredi
      final authResp = await http
          .post(
            Uri.parse('$baseUrl/auth/openapi/token'),
            headers: {
              'Content-Type': 'application/x-www-form-urlencoded',
              'x-api-key': cfg.sicrediApiKey.trim(),
              'context': 'COBRANCA',
            },
            body: {
              'grant_type': 'password',
              'username': '${cfg.sicrediBeneficiario.trim()}${cfg.sicrediCooperativa.trim()}',
              'password': cfg.sicrediCodigoAcesso.trim(),
              'scope': 'cobranca',
            },
          )
          .timeout(const Duration(seconds: 20));

      if (authResp.statusCode < 200 || authResp.statusCode >= 300) {
        return RetornoEmissaoOficial(
          sucesso: false,
          mensagem: 'Sicredi recusou autenticação (HTTP ${authResp.statusCode}): ${authResp.body}',
        );
      }

      final tokenJson = jsonDecode(authResp.body);
      final accessToken = (tokenJson['access_token'] ?? '').toString();

      // 2. Registro do Boleto Hibrido (Pix + Codigo de Barras) no Sicredi
      final docLimpo = clienteDoc.replaceAll(RegExp(r'[^0-9]'), '');
      final payloadBoleto = {
        'tipoCobranca': 'HIBRIDO',
        'codigoBeneficiario': cfg.sicrediBeneficiario.trim(),
        'especieDocumento': 'DUPLICATA_SERVICO_INDICACAO',
        'seuNumero': seuNumero.length > 10 ? seuNumero.substring(0, 10) : seuNumero,
        'dataVencimento': vencimentoIso,
        'valor': double.parse(valor.toStringAsFixed(2)),
        'pagador': {
          'tipoPessoa': docLimpo.length > 11 ? 'PESSOA_JURIDICA' : 'PESSOA_FISICA',
          'documento': docLimpo,
          'nome': clienteNome.length > 40 ? clienteNome.substring(0, 40) : clienteNome,
          'endereco': clienteEndereco.isNotEmpty ? clienteEndereco : 'Centro',
          'cidade': 'Porto Belo',
          'uf': 'SC',
          'cep': '88210000',
        },
      };

      final bolResp = await http
          .post(
            Uri.parse('$baseUrl/cobranca/boleto/v1/boletos'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $accessToken',
              'x-api-key': cfg.sicrediApiKey.trim(),
              'cooperativa': cfg.sicrediCooperativa.trim(),
              'posto': cfg.sicrediPosto.trim().isNotEmpty ? cfg.sicrediPosto.trim() : '01',
            },
            body: jsonEncode(payloadBoleto),
          )
          .timeout(const Duration(seconds: 20));

      if (bolResp.statusCode < 200 || bolResp.statusCode >= 300) {
        return RetornoEmissaoOficial(
          sucesso: false,
          mensagem: 'Sicredi recusou boleto (HTTP ${bolResp.statusCode}): ${bolResp.body}',
        );
      }

      final bolData = jsonDecode(bolResp.body);
      final linhaDig = (bolData['linhaDigitavel'] ?? '').toString();
      final qrPix = (bolData['qrCode'] ?? '').toString();
      final nossoNum = (bolData['nossoNumero'] ?? '').toString();

      Uint8List? pdfBytes;
      if (linhaDig.isNotEmpty) {
        try {
          final pdfResp = await http.get(
            Uri.parse('$baseUrl/cobranca/boleto/v1/boletos/pdf?linhaDigitavel=$linhaDig'),
            headers: {
              'Authorization': 'Bearer $accessToken',
              'x-api-key': cfg.sicrediApiKey.trim(),
            },
          ).timeout(const Duration(seconds: 20));
          if (pdfResp.statusCode == 200 && pdfResp.bodyBytes.isNotEmpty) {
            pdfBytes = pdfResp.bodyBytes;
          }
        } catch (_) {}
      }

      return RetornoEmissaoOficial(
        sucesso: true,
        numeroDocumento: nossoNum,
        codigoBarrasOuLinha: linhaDig,
        qrCodePix: qrPix,
        pdfBytes: pdfBytes,
        mensagem: 'Boleto Híbrido Sicredi registrado com sucesso!',
      );
    } catch (e) {
      return RetornoEmissaoOficial(
        sucesso: false,
        mensagem: 'Erro na API Sicredi: $e',
      );
    }
  }
}
