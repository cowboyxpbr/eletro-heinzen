import 'app_base.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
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
    this.ambiente = 'producao',
    this.cnpjPrestador = '25454483000125',
    this.inscricaoMunicipal = '164724',
    this.codigoTributacaoNac = '14.01.01',
    this.itemNbs = '101061100',
    this.codigoIndicadorOperacao = '020202',
    this.municipioPrestador = '4202008',
    this.aliquotaIss = 2.67,
    this.pfxNomeArquivo = '',
    this.pfxBase64 = '',
    this.pfxSenha = '',
    this.provedorFiscal = 'Notaas',
    this.apiFiscalUrl = 'https://platform.notaas.com.br/api/v1/emitir',
    this.apiFiscalToken = '',
    this.sicrediApiKey = '680312cc-975e-4460-9a00-f862935bb894',
    this.sicrediCodigoAcesso = '4549C21FF91F7EDE5F3B754C925A6E9C2F006A8BB953F481DDE911ADA2516661',
    this.sicrediCooperativa = '2606',
    this.sicrediPosto = '22',
    this.sicrediBeneficiario = '06985',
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
        codigoTributacaoNac: ((m['codigo_tributacao_nac'] == null || m['codigo_tributacao_nac'].toString().trim() == '07.02.01') ? '14.01.01' : m['codigo_tributacao_nac']).toString(),
        itemNbs: (m['item_nbs'] ?? '101061100').toString(),
        codigoIndicadorOperacao: (m['codigo_indicador_operacao'] ?? '020202').toString(),
        municipioPrestador: (m['municipio_prestador'] ?? '4202008').toString(),
        aliquotaIss: (m['aliquota_iss'] is num) ? (m['aliquota_iss'] as num).toDouble() : 2.67,
        pfxNomeArquivo: (m['pfx_nome'] ?? '').toString(),
        pfxBase64: (m['pfx_base64'] ?? '').toString(),
        pfxSenha: (m['pfx_senha'] ?? '').toString(),
        provedorFiscal: (m['provedor_fiscal'] ?? 'Notaas').toString(),
        apiFiscalUrl: (m['api_fiscal_url'] ?? 'https://platform.notaas.com.br/api/v1/emitir').toString(),
        apiFiscalToken: (m['api_fiscal_token'] ?? '').toString(),
        sicrediApiKey: (m['sicredi_api_key'] ?? '').toString(),
        sicrediCodigoAcesso: ((m['sicredi_codigo_acesso'] == null || m['sicredi_codigo_acesso'].toString().trim().isEmpty) ? '4549C21FF91F7EDE5F3B754C925A6E9C2F006A8BB953F481DDE911ADA2516661' : m['sicredi_codigo_acesso']).toString(),
        sicrediCooperativa: ((m['sicredi_cooperativa'] == null || m['sicredi_cooperativa'].toString().trim().isEmpty) ? '2606' : m['sicredi_cooperativa']).toString(),
        sicrediPosto: ((m['sicredi_posto'] == null || m['sicredi_posto'].toString().trim().isEmpty || m['sicredi_posto'].toString().trim() == '01') ? '22' : m['sicredi_posto']).toString(),
        sicrediBeneficiario: ((m['sicredi_beneficiario'] == null || m['sicredi_beneficiario'].toString().trim().isEmpty) ? '06985' : m['sicredi_beneficiario']).toString(),
      );
}

class RetornoEmissaoOficial {
  final bool sucesso;
  final String mensagem;
  final String numeroDocumento;
  final String invoiceId;
  final String pdfUrl;
  final String xmlUrl;
  final String codigoBarrasOuLinha;
  final String qrCodePix;
  final Uint8List? pdfBytes;
  final Uint8List? xmlBytes;

  RetornoEmissaoOficial({
    required this.sucesso,
    required this.mensagem,
    this.numeroDocumento = '',
    this.invoiceId = '',
    this.pdfUrl = '',
    this.xmlUrl = '',
    this.codigoBarrasOuLinha = '',
    this.qrCodePix = '',
    this.pdfBytes,
    this.xmlBytes,
  });
}

class ServicoFiscalBancario {
  static const String _kConfig = 'eh_config_fiscal_bancaria_v1';
  static final RegExp _regCfgCloud = RegExp(r'\[CFG_FISCAL\](.*?)\[/CFG_FISCAL\]', dotAll: true);
  static const String _chaveMestra = 'EH_FISCAL_AES_KEY_2026_25454483000125';

  // Criptografia simetrica com keystream SHA-256 (funciona 100% identica na Web e no Android)
  static String _cifrarTexto(String texto) {
    final dados = utf8.encode(texto);
    final out = Uint8List(dados.length);
    List<int> blocoChave = sha256.convert(utf8.encode(_chaveMestra)).bytes;
    for (int i = 0; i < dados.length; i++) {
      if (i > 0 && i % 32 == 0) {
        blocoChave = sha256.convert([...blocoChave, i & 0xFF]).bytes;
      }
      out[i] = dados[i] ^ blocoChave[i % 32];
    }
    return base64Encode(out);
  }

  static String _decifrarTexto(String b64) {
    final dados = base64Decode(b64.trim());
    final out = Uint8List(dados.length);
    List<int> blocoChave = sha256.convert(utf8.encode(_chaveMestra)).bytes;
    for (int i = 0; i < dados.length; i++) {
      if (i > 0 && i % 32 == 0) {
        blocoChave = sha256.convert([...blocoChave, i & 0xFF]).bytes;
      }
      out[i] = dados[i] ^ blocoChave[i % 32];
    }
    return utf8.decode(out);
  }

  static Future<ConfigFiscalBancaria> carregarConfig() async {
    ConfigFiscalBancaria? cfgLocal;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kConfig);
      if (raw != null && raw.trim().isNotEmpty) {
        cfgLocal = ConfigFiscalBancaria.fromMap(Map<String, dynamic>.from(jsonDecode(raw)));
      }
    } catch (_) {}

    // Busca versao sincronizada na nuvem (Supabase) para manter Web <-> Celular 100% iguais
    try {
      final res = await supabase
          .from('usuarios')
          .select('id, pergunta_secreta')
          .ilike('cargo', 'master')
          .order('id', ascending: true)
          .timeout(const Duration(seconds: 5));

      for (final row in (res as List)) {
        final pBruta = (row['pergunta_secreta'] ?? '').toString();
        final match = _regCfgCloud.firstMatch(pBruta);
        if (match != null) {
          final jsonDecifrado = _decifrarTexto(match.group(1)!);
          final cfgNuvem = ConfigFiscalBancaria.fromMap(Map<String, dynamic>.from(jsonDecode(jsonDecifrado)));
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(_kConfig, jsonEncode(cfgNuvem.toMap()));
          return cfgNuvem;
        }
      }

      // Se ainda nao subiu para a nuvem mas ja existe salva localmente (ex: no PC Web), sobe automaticamente!
      if (cfgLocal != null && (cfgLocal.temApiFiscal || cfgLocal.temCertificado || cfgLocal.temSicredi)) {
        await salvarConfig(cfgLocal);
      }
    } catch (_) {}

    return cfgLocal ?? ConfigFiscalBancaria();
  }

  static Future<void> salvarConfig(ConfigFiscalBancaria cfg) async {
    final jsonStr = jsonEncode(cfg.toMap());
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kConfig, jsonStr);

    try {
      final cifrado = _cifrarTexto(jsonStr);
      final res = await supabase
          .from('usuarios')
          .select('id, pergunta_secreta')
          .ilike('cargo', 'master')
          .order('id', ascending: true)
          .limit(1)
          .timeout(const Duration(seconds: 6));

      if ((res as List).isNotEmpty) {
        final row = res.first;
        final pLimpa = (row['pergunta_secreta'] ?? '').toString().replaceAll(_regCfgCloud, '').trim();
        final pNova = pLimpa.isEmpty ? '[CFG_FISCAL]$cifrado[/CFG_FISCAL]' : '$pLimpa\n[CFG_FISCAL]$cifrado[/CFG_FISCAL]';
        await supabase.from('usuarios').update({'pergunta_secreta': pNova}).eq('id', row['id']).timeout(const Duration(seconds: 6));
      }
    } catch (_) {}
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
    String? clienteLogradouro,
    String? clienteBairro,
    String? clienteCidade,
    String? clienteUf,
    String? clienteCep,
    bool obraEnderecoDiferente = false,
    String? obraLogradouro,
    String? obraNumero,
    String? obraBairro,
    String? obraCidade,
    String? obraUf,
    String? obraCep,
  }) async {
    final bool ehNotaas = cfg.provedorFiscal.toLowerCase().contains('notaas') || cfg.apiFiscalUrl.toLowerCase().contains('notaas');

    if (!ehNotaas && !cfg.temCertificado) {
      return RetornoEmissaoOficial(
        sucesso: false,
        mensagem: 'Certificado Digital A1 (.pfx + senha) não carregado. Configure em Gestão de Usuários e Cargos.',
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
        mensagem: 'Falta preencher a API Key (x-api-key) da Notaas em Gestão de Usuários e Cargos -> Certificado A1 & API.',
      );
    }

    try {
      final codTribRaw = (codigoTributacaoPersonalizado != null && codigoTributacaoPersonalizado.trim().isNotEmpty)
          ? codigoTributacaoPersonalizado.trim()
          : cfg.codigoTributacaoNac.trim();
      final codTribNotaas = codTribRaw.replaceAll(RegExp(r'[^0-9]'), '');
      final nbsFinal = ((itemNbsPersonalizado != null && itemNbsPersonalizado.trim().isNotEmpty)
              ? itemNbsPersonalizado.trim()
              : cfg.itemNbs.trim())
          .replaceAll(RegExp(r'[^0-9]'), '');
      final aliqFinal = (aliquotaPersonalizada != null && aliquotaPersonalizada > 0)
          ? aliquotaPersonalizada
          : cfg.aliquotaIss;

      final double vServ = double.parse(valorTotal.toStringAsFixed(2));
      final agora = DateTime.now();
      final competenciaMes = '${agora.year.toString().padLeft(4, '0')}-${agora.month.toString().padLeft(2, '0')}';

      String nomeTomFinal = clienteNome.trim();
      String logFinal = (clienteLogradouro ?? '').trim();
      String numEndFinal = 'S/N';
      String baiFinal = (clienteBairro ?? '').trim();
      String cidFinal = (clienteCidade ?? '').trim();
      String ufFinal = (clienteUf ?? '').trim().toUpperCase();
      String cepFinal = (clienteCep ?? '').replaceAll(RegExp(r'[^0-9]'), '');

      // Se for CNPJ e estiver faltando CEP valido no app, consulta a Receita Federal (BrasilAPI) para evitar erro E0240!
      if (docTomador.length == 14 && (cepFinal.length != 8 || cepFinal == '88220000' || cepFinal == '88210000')) {
        try {
          final rCnpj = await http.get(Uri.parse('https://brasilapi.com.br/api/cnpj/v1/$docTomador')).timeout(const Duration(seconds: 6));
          if (rCnpj.statusCode == 200) {
            final rec = jsonDecode(rCnpj.body);
            if (rec is Map) {
              final cepRec = (rec['cep'] ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');
              if (cepRec.length == 8) cepFinal = cepRec;
              if ((rec['razao_social'] ?? '').toString().trim().isNotEmpty) nomeTomFinal = rec['razao_social'].toString().trim();
              if ((rec['logradouro'] ?? '').toString().trim().isNotEmpty) logFinal = rec['logradouro'].toString().trim();
              if ((rec['numero'] ?? '').toString().trim().isNotEmpty) numEndFinal = rec['numero'].toString().trim();
              if ((rec['bairro'] ?? '').toString().trim().isNotEmpty) baiFinal = rec['bairro'].toString().trim();
              if ((rec['municipio'] ?? '').toString().trim().isNotEmpty) cidFinal = rec['municipio'].toString().trim();
              if ((rec['uf'] ?? '').toString().trim().isNotEmpty) ufFinal = rec['uf'].toString().trim().toUpperCase();
            }
          }
        } catch (_) {}
      }

      String ibgeTomador = '';
      // 2. Validacao cruzada no ViaCEP: garante que o CEP existe e sincroniza Cidade/UF/IBGE com a base oficial dos Correios/Sefin (elimina E0240 e E0380)
      if (cepFinal.length == 8) {
        try {
          final rVia = await http.get(Uri.parse('https://viacep.com.br/ws/$cepFinal/json/')).timeout(const Duration(seconds: 4));
          if (rVia.statusCode == 200) {
            final dVia = jsonDecode(rVia.body);
            if (dVia is Map && dVia['erro'] != true) {
              if ((dVia['localidade'] ?? '').toString().trim().isNotEmpty) cidFinal = dVia['localidade'].toString().trim();
              if ((dVia['uf'] ?? '').toString().trim().isNotEmpty) ufFinal = dVia['uf'].toString().trim().toUpperCase();
              final ibgeV = (dVia['ibge'] ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');
              if (ibgeV.length == 7) ibgeTomador = ibgeV;
              if ((logFinal.isEmpty || logFinal == 'Centro') && (dVia['logradouro'] ?? '').toString().trim().isNotEmpty) {
                logFinal = dVia['logradouro'].toString().trim();
              }
              if ((baiFinal.isEmpty || baiFinal == 'Centro') && (dVia['bairro'] ?? '').toString().trim().isNotEmpty) {
                baiFinal = dVia['bairro'].toString().trim();
              }
            } else {
              // CEP inexistente ou CEP geral antigo desativado pelos Correios
              cepFinal = '';
            }
          }
        } catch (_) {}
      }

      // 3. Se o CEP ainda estiver vazio/invalido, busca automaticamente no ViaCEP pela UF + Cidade + Rua do cliente
      if (cepFinal.length != 8 && cidFinal.isNotEmpty) {
        try {
          final ufBusca = ufFinal.length == 2 ? ufFinal : 'SC';
          final cidLimpa = cidFinal.split('-').first.split('/').first.trim();
          String ruaBusca = logFinal.split(',').first.replaceAll(RegExp(r'\b\d+\b'), '').trim();
          if (ruaBusca.length < 3) ruaBusca = 'Avenida';
          final urlBusca = Uri.parse('https://viacep.com.br/ws/$ufBusca/${Uri.encodeComponent(cidLimpa)}/${Uri.encodeComponent(ruaBusca)}/json/');
          final rBusca = await http.get(urlBusca).timeout(const Duration(seconds: 5));
          if (rBusca.statusCode == 200) {
            final listaVia = jsonDecode(rBusca.body);
            if (listaVia is List && listaVia.isNotEmpty && listaVia.first is Map) {
              final item = listaVia.first as Map;
              final cAchado = (item['cep'] ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');
              if (cAchado.length == 8) {
                cepFinal = cAchado;
                final ibgeB = (item['ibge'] ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');
                if (ibgeB.length == 7) ibgeTomador = ibgeB;
                if ((item['localidade'] ?? '').toString().trim().isNotEmpty) cidFinal = item['localidade'].toString().trim();
                if ((item['uf'] ?? '').toString().trim().isNotEmpty) ufFinal = item['uf'].toString().trim().toUpperCase();
                if (baiFinal.isEmpty && (item['bairro'] ?? '').toString().trim().isNotEmpty) baiFinal = item['bairro'].toString().trim();
              }
            }
          }
        } catch (_) {}
      }

      if (logFinal.isEmpty) logFinal = 'Centro';
      if (baiFinal.isEmpty) baiFinal = 'Centro';
      if (cidFinal.isEmpty) cidFinal = 'Porto Belo';
      if (ufFinal.isEmpty) ufFinal = 'SC';
      if (cepFinal.length != 8) cepFinal = '88210000';

      String urlEndpoint = cfg.apiFiscalUrl.trim();
      if (ehNotaas && (urlEndpoint.isEmpty || urlEndpoint.contains('api.notaas.com.br'))) {
        urlEndpoint = 'https://platform.notaas.com.br/api/v1/emitir';
      }

      final Map<String, dynamic> tomadorNotaas = {
        if (docTomador.length == 14) 'cnpj': docTomador else 'cpf': docTomador,
        'nome': nomeTomFinal,
        if (clienteEmail.trim().isNotEmpty) 'email': clienteEmail.trim(),
        'endereco': {
          'logradouro': logFinal,
          'numero': numEndFinal,
          'bairro': baiFinal,
          'cidade': cidFinal,
          'uf': ufFinal,
          'cep': cepFinal,
        },
      };

      String ibgeLocalPrestacao = ibgeTomador;
      String cepObraEnvio = (obraEnderecoDiferente && obraCep != null && obraCep.replaceAll(RegExp(r'[^0-9]'), '').length == 8)
          ? obraCep.replaceAll(RegExp(r'[^0-9]'), '')
          : cepFinal;
      String cidObraEnvio = (obraEnderecoDiferente && obraCidade != null && obraCidade.trim().isNotEmpty) ? obraCidade.trim() : cidFinal;
      String ufObraEnvio = (obraEnderecoDiferente && obraUf != null && obraUf.trim().isNotEmpty) ? obraUf.trim().toUpperCase() : ufFinal;

      if (obraEnderecoDiferente && cepObraEnvio.length == 8) {
        try {
          final rViaObra = await http.get(Uri.parse('https://viacep.com.br/ws/$cepObraEnvio/json/')).timeout(const Duration(seconds: 4));
          if (rViaObra.statusCode == 200) {
            final dObra = jsonDecode(rViaObra.body);
            if (dObra is Map && dObra['erro'] != true) {
              final ibgeO = (dObra['ibge'] ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');
              if (ibgeO.length == 7) ibgeLocalPrestacao = ibgeO;
              if ((dObra['localidade'] ?? '').toString().trim().isNotEmpty) cidObraEnvio = dObra['localidade'].toString().trim();
              if ((dObra['uf'] ?? '').toString().trim().isNotEmpty) ufObraEnvio = dObra['uf'].toString().trim().toUpperCase();
            }
          }
        } catch (_) {}
      }

      if (ibgeLocalPrestacao.length != 7) {
        final cNorm = cidObraEnvio.toLowerCase();
        if (cNorm.contains('itapema')) ibgeLocalPrestacao = '4208302';
        else if (cNorm.contains('porto belo')) ibgeLocalPrestacao = '4213500';
        else if (cNorm.contains('bombinhas')) ibgeLocalPrestacao = '4202453';
        else if (cNorm.contains('balne')) ibgeLocalPrestacao = '4202008';
        else if (cNorm.contains('cambori')) ibgeLocalPrestacao = '4203204';
        else if (cNorm.contains('tijucas')) ibgeLocalPrestacao = '4218004';
        else if (cNorm.contains('itaja')) ibgeLocalPrestacao = '4208203';
        else if (cNorm.contains('florian')) ibgeLocalPrestacao = '4205407';
      }

      final Map<String, dynamic> payload = ehNotaas
          ? {
              if (numeroOS.trim().isNotEmpty) 'referencia': numeroOS.trim(),
              'competencia': competenciaMes,
              'tomador': tomadorNotaas,
              'servico': {
                'codigo': codTribNotaas.isNotEmpty ? codTribNotaas : '140101',
                'descricao': discriminacaoServico,
                if (nbsFinal.isNotEmpty) 'nbs': nbsFinal,
                if (ibgeLocalPrestacao.length == 7) 'localPrestacao': ibgeLocalPrestacao,
                if (const ['070201','070202','070401','070501','070502','070601','070602','070701','070801','071701','071901','141403','141404'].contains(codTribNotaas.isNotEmpty ? codTribNotaas : '070201'))
                  'obra': {
                    'endereco': obraEnderecoDiferente
                        ? {
                            'logradouro': (obraLogradouro != null && obraLogradouro.trim().isNotEmpty) ? obraLogradouro.trim() : logFinal,
                            'numero': (obraNumero != null && obraNumero.trim().isNotEmpty) ? obraNumero.trim() : 'S/N',
                            'bairro': (obraBairro != null && obraBairro.trim().isNotEmpty) ? obraBairro.trim() : baiFinal,
                            'cidade': cidObraEnvio,
                            'uf': ufObraEnvio,
                            'cep': cepObraEnvio,
                          }
                        : {
                            'logradouro': logFinal,
                            'numero': numEndFinal,
                            'bairro': baiFinal,
                            'cidade': cidFinal,
                            'uf': ufFinal,
                            'cep': cepFinal,
                          },
                  },
              },
              'valores': {
                'total': vServ,
                'aliquotaIss': aliqFinal,
                'issRetido': issRetidoPeloTomador,
              },
            }
          : {
              'ambiente': cfg.ambiente,
              'prestador': {
                'cnpj': cfg.cnpjPrestador.replaceAll(RegExp(r'[^0-9]'), ''),
                'inscricao_municipal': cfg.inscricaoMunicipal.trim(),
                'certificado_pfx_base64': cfg.pfxBase64,
                'certificado_senha': cfg.pfxSenha,
              },
              'tomador': {
                'cpf_cnpj': docTomador,
                'razao_social': nomeTomFinal,
                'email': clienteEmail.trim(),
              },
              'servico': {
                'codigo_tributacao_nacional': codTribRaw,
                'item_nbs': nbsFinal,
                'aliquota_iss': aliqFinal,
                'iss_retido': issRetidoPeloTomador,
                'valor_servicos': vServ,
                'discriminacao': discriminacaoServico,
                'numero_ordem_servico_b2b': numeroOS,
              },
            };

      final Map<String, String> headers = ehNotaas
          ? {'Content-Type': 'application/json', 'x-api-key': cfg.apiFiscalToken.trim()}
          : {'Content-Type': 'application/json', 'Authorization': 'Bearer ${cfg.apiFiscalToken.trim()}'};

      final Uri uriPost = kIsWeb ? Uri.parse('/api/notaas') : Uri.parse(urlEndpoint);
      final Map<String, String> headersPost = kIsWeb ? {...headers, 'x-target-url': urlEndpoint} : headers;

      final resp = await http
          .post(uriPost, headers: headersPost, body: jsonEncode(payload))
          .timeout(const Duration(seconds: 30));

      Map<String, dynamic> bodyMap = {};
      try {
        final dec = jsonDecode(resp.body);
        if (dec is Map) bodyMap = Map<String, dynamic>.from(dec);
      } catch (_) {}

      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        dynamic dataObj = bodyMap['data'] is Map ? bodyMap['data'] : (bodyMap['invoice'] is Map ? bodyMap['invoice'] : bodyMap);
        final String idNota = (dataObj['invoiceId'] ?? dataObj['id'] ?? bodyMap['invoiceId'] ?? bodyMap['id'] ?? '').toString();
        if (idNota.isNotEmpty) { registrarInvoiceIdNotaas(idNota); }
        String numNota = (dataObj['numero'] ?? dataObj['numeroNota'] ?? dataObj['numero_nfse'] ?? bodyMap['numero'] ?? '').toString();
        String statusNota = (dataObj['status'] ?? bodyMap['status'] ?? 'queued').toString().toLowerCase();
        String pdfUrlDirect = (dataObj['pdfUrl'] ?? dataObj['danfseUrl'] ?? dataObj['danfe_url'] ?? '').toString();
        String xmlUrlDirect = (dataObj['xmlUrl'] ?? dataObj['xml_url'] ?? '').toString();

        // Faz polling em /api/v1/invoices/{invoiceId}/status ate o governo autorizar (issued) ou rejeitar (error)
        if (ehNotaas && idNota.isNotEmpty && (statusNota == 'queued' || statusNota == 'processing' || statusNota == 'pending' || statusNota == 'validated')) {
          final String urlStatus = 'https://platform.notaas.com.br/api/v1/invoices/$idNota/status';
          final Uri uriSt = kIsWeb ? Uri.parse('/api/notaas') : Uri.parse(urlStatus);
          final Map<String, String> headersSt = kIsWeb
              ? {'x-api-key': cfg.apiFiscalToken.trim(), 'x-target-url': urlStatus}
              : {'x-api-key': cfg.apiFiscalToken.trim()};

          for (int tent = 0; tent < 10; tent++) {
            await Future.delayed(const Duration(milliseconds: 2500));
            try {
              final rSt = await http.get(uriSt, headers: headersSt).timeout(const Duration(seconds: 12));
              if (rSt.statusCode >= 200 && rSt.statusCode < 300) {
                final stDec = jsonDecode(rSt.body);
                if (stDec is Map) {
                  final stObj = stDec['data'] is Map ? stDec['data'] : stDec;
                  statusNota = (stObj['status'] ?? statusNota).toString().toLowerCase();
                  String nTmp = (stObj['numero'] ?? stObj['numeroNota'] ?? stObj['nfseNumero'] ?? '').toString().trim();
                  if (nTmp.isEmpty || nTmp.length > 20) {
                    final ch = (stObj['chNFSe'] ?? stObj['numeroNfe'] ?? '').toString().trim();
                    final mCh = RegExp(r'25454483000125(\d{13})').firstMatch(ch);
                    if (mCh != null) {
                      nTmp = (int.tryParse(mCh.group(1)!) ?? 0).toString();
                    }
                  }
                  if (nTmp.isNotEmpty) numNota = nTmp;
                  final pTmp = (stObj['pdfUrl'] ?? stObj['danfseUrl'] ?? stObj['danfe_url'] ?? '').toString();
                  if (pTmp.isNotEmpty) pdfUrlDirect = pTmp;
                  final xTmp = (stObj['xmlUrl'] ?? stObj['xml_url'] ?? '').toString();
                  if (xTmp.isNotEmpty) xmlUrlDirect = xTmp;

                  if (statusNota == 'error' || statusNota == 'rejected' || statusNota == 'erro' || statusNota == 'rejeitada') {
                    final codErr = (stObj['errorCode'] ?? stObj['cod_rejeicao'] ?? stObj['code'] ?? '').toString();
                    final msgErr = (stObj['errorMessage'] ?? stObj['msg_rejeicao'] ?? stObj['message'] ?? stObj['error'] ?? rSt.body).toString();
                    return RetornoEmissaoOficial(
                      sucesso: false,
                      mensagem: 'Rejeição Sefin/Notaas${codErr.isNotEmpty ? ' [$codErr]' : ''}: $msgErr',
                    );
                  }
                  if (statusNota == 'issued' || statusNota == 'authorized' || statusNota == 'emitida') {
                    break;
                  }
                }
              }
            } catch (_) {}
          }
        }

        Uint8List? pdfBytes;
        final pdfB64 = (dataObj['pdf_base64'] ?? dataObj['danfse_base64'] ?? '').toString();
        if (pdfB64.isNotEmpty) {
          try { pdfBytes = base64Decode(pdfB64); } catch (_) {}
        }

        final String urlPdfFinal = pdfUrlDirect.isNotEmpty
            ? pdfUrlDirect
            : (ehNotaas && idNota.isNotEmpty ? 'https://platform.notaas.com.br/api/v1/invoices/$idNota/pdf' : '');
        final String urlXmlFinal = xmlUrlDirect.isNotEmpty
            ? xmlUrlDirect
            : (ehNotaas && idNota.isNotEmpty ? 'https://platform.notaas.com.br/api/v1/invoices/$idNota/xml' : '');

        Uint8List? xmlBytes;
        if (ehNotaas && idNota.isNotEmpty && (statusNota == 'issued' || statusNota == 'authorized' || statusNota == 'emitida')) {
          if (pdfBytes == null && urlPdfFinal.isNotEmpty) {
            pdfBytes = await baixarArquivoNotaas(cfg, urlPdfFinal);
          }
          if (urlXmlFinal.isNotEmpty) {
            xmlBytes = await baixarArquivoNotaas(cfg, urlXmlFinal);
          }
        }

        if (numNota.isEmpty && idNota.isNotEmpty) numNota = idNota;

        return RetornoEmissaoOficial(
          sucesso: true,
          numeroDocumento: numNota,
          invoiceId: idNota,
          pdfUrl: urlPdfFinal,
          xmlUrl: urlXmlFinal,
          pdfBytes: pdfBytes,
          xmlBytes: xmlBytes,
          mensagem: (statusNota == 'issued' || statusNota == 'authorized' || statusNota == 'emitida')
              ? 'NFS-e Oficial Autorizada! Nº $numNota'
              : 'Nota em processamento ($statusNota • ID: $idNota). Confira no painel Notaas.',
        );
      } else {
        final erroApi = (bodyMap['error'] ?? bodyMap['message'] ?? bodyMap['mensagem'] ?? resp.body).toString();
        return RetornoEmissaoOficial(
          sucesso: false,
          mensagem: 'Retorno API Notaas (HTTP ${resp.statusCode}): $erroApi',
        );
      }
    } catch (e) {
      return RetornoEmissaoOficial(
        sucesso: false,
        mensagem: 'Falha de comunicação com API Notaas: $e',
      );
    }
  }

  static const String _kHistIdsNotaas = 'eh_hist_invoice_ids_notaas_v1';

  static Future<void> registrarInvoiceIdNotaas(String invoiceId) async {
    final id = invoiceId.trim();
    if (id.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final List<String> atuais = prefs.getStringList(_kHistIdsNotaas) ?? [];
      if (!atuais.contains(id)) {
        atuais.insert(0, id);
        await prefs.setStringList(_kHistIdsNotaas, atuais.take(50).toList());
      }
    } catch (_) {}
  }

  static Future<List<Map<String, dynamic>>> listarNotasRecentesNotaas(ConfigFiscalBancaria cfg) async {
    if (!cfg.temApiFiscal) return [];
    final List<Map<String, dynamic>> resultado = [];
    final Set<String> idsParaConsultar = {
      'b7e563b4-e264-47eb-a40b-205c8c303d17', // OS-893093 (Villa dos Corais - NF 255)
      '42d0c086-1995-4dab-9e10-ffed92a34934', // OS-845035 (Monaco Tour)
      '471f3027-f6ed-4e20-8cf5-e16a8011da16', // OS-538164 (Costa Insolaratta)
    };

    try {
      final prefs = await SharedPreferences.getInstance();
      final salvos = prefs.getStringList(_kHistIdsNotaas) ?? [];
      idsParaConsultar.addAll(salvos.where((s) => s.trim().isNotEmpty));
    } catch (_) {}

    try {
      final rows = await supabase.from('servicos').select('descricao').order('id', ascending: false).limit(40).timeout(const Duration(seconds: 5));
      for (final r in (rows as List)) {
        final d = (r['descricao'] ?? '').toString();
        for (final m in RegExp(r'[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}').allMatches(d)) {
          idsParaConsultar.add(m.group(0)!);
        }
      }
    } catch (_) {}

    for (final id in idsParaConsultar) {
      try {
        final urlSt = 'https://platform.notaas.com.br/api/v1/invoices/$id/status';
        final uri = kIsWeb ? Uri.parse('/api/notaas') : Uri.parse(urlSt);
        final headers = kIsWeb
            ? {'x-api-key': cfg.apiFiscalToken.trim(), 'x-target-url': urlSt}
            : {'x-api-key': cfg.apiFiscalToken.trim()};
        final resp = await http.get(uri, headers: headers).timeout(const Duration(seconds: 10));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final dec = jsonDecode(resp.body);
          if (dec is Map) {
            final stObj = dec['data'] is Map ? dec['data'] as Map : dec;
            final status = (stObj['status'] ?? '').toString().trim();
            final ref = (stObj['referencia'] ?? stObj['reference'] ?? '').toString().trim();
            String numNf = (stObj['numero'] ?? stObj['numeroNota'] ?? '').toString().trim();
            if (numNf.isEmpty || numNf.length > 20) {
              final ch = (stObj['chNFSe'] ?? stObj['numeroNfe'] ?? '').toString().trim();
              final mCh = RegExp(r'25454483000125(\d{13})').firstMatch(ch);
              if (mCh != null) {
                numNf = (int.tryParse(mCh.group(1)!) ?? 0).toString();
              }
            }
            if (numNf.isEmpty || numNf == '0') numNf = id;
            final pdfU = (stObj['pdfUrl'] ?? 'https://platform.notaas.com.br/api/v1/invoices/$id/pdf').toString();
            final xmlU = (stObj['xmlUrl'] ?? 'https://platform.notaas.com.br/api/v1/invoices/$id/xml').toString();
            resultado.add({
              'id': id,
              'numero': numNf,
              'status': status,
              'referencia': ref,
              'cliente': ref.isNotEmpty ? 'Ref. $ref' : 'NFS-e Oficial',
              'documento': '',
              'valor': stObj['valor'] ?? '-',
              'data': (stObj['emittedAt'] ?? '').toString(),
              'pdfUrl': pdfU,
              'xmlUrl': xmlU,
            });
          }
        }
      } catch (_) {}
    }
    return resultado;
  }
  static Future<Uint8List?> baixarArquivoNotaas(ConfigFiscalBancaria cfg, String urlAlvo) async {
    if (urlAlvo.trim().isEmpty || !cfg.temApiFiscal) return null;
    try {
      final uri = kIsWeb ? Uri.parse('/api/notaas') : Uri.parse(urlAlvo.trim());
      final headers = kIsWeb
          ? {'x-api-key': cfg.apiFiscalToken.trim(), 'x-target-url': urlAlvo.trim()}
          : {'x-api-key': cfg.apiFiscalToken.trim()};
      final resp = await http.get(uri, headers: headers).timeout(const Duration(seconds: 20));
      if (resp.statusCode >= 200 && resp.statusCode < 300 && resp.bodyBytes.length > 50) {
        return resp.bodyBytes;
      }
    } catch (_) {}
    return null;
  }

  static Future<RetornoEmissaoOficial> emitirBoletoSicrediOficial({
    required ConfigFiscalBancaria cfg,
    required String clienteNome,
    required String clienteDoc,
    required String clienteEndereco,
    required double valor,
    required String vencimentoIso, // yyyy-MM-dd
    required String seuNumero,
    String? clienteCidade,
    String? clienteUf,
    String? clienteCep,
    bool obraEnderecoDiferente = false,
    String? obraLogradouro,
    String? obraNumero,
    String? obraBairro,
    String? obraCidade,
    String? obraUf,
    String? obraCep,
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
      final docLimpo = clienteDoc.replaceAll(RegExp(r'[^0-9]'), '');
      if (docLimpo.length != 11 && docLimpo.length != 14) {
        return RetornoEmissaoOficial(
          sucesso: false,
          mensagem: 'CPF/CNPJ do pagador inválido ($clienteDoc). Informe 11 ou 14 dígitos para registrar o boleto no Sicredi.',
        );
      }

      // Auto-cadastro do Pagador: se faltar CEP, endereco ou cidade e for CNPJ, busca na Receita Federal (BrasilAPI) + ViaCEP
      String nomePag = clienteNome.trim();
      String endPag = clienteEndereco.trim();
      String cidPag = (clienteCidade ?? '').trim();
      String ufPag = (clienteUf ?? 'SC').trim().toUpperCase();
      String cepPag = (clienteCep ?? '').replaceAll(RegExp(r'[^0-9]'), '');

      if (docLimpo.length == 14 && (cepPag.length != 8 || endPag.isEmpty || cidPag.isEmpty)) {
        try {
          final rCnpj = await http.get(Uri.parse('https://brasilapi.com.br/api/cnpj/v1/$docLimpo')).timeout(const Duration(seconds: 6));
          if (rCnpj.statusCode == 200) {
            final rec = jsonDecode(rCnpj.body);
            if (rec is Map) {
              final cepR = (rec['cep'] ?? '').toString().replaceAll(RegExp(r'[^0-9]'), '');
              if (cepPag.length != 8 && cepR.length == 8) cepPag = cepR;
              if ((rec['razao_social'] ?? '').toString().trim().isNotEmpty) nomePag = rec['razao_social'].toString().trim();
              if (endPag.isEmpty && (rec['logradouro'] ?? '').toString().trim().isNotEmpty) {
                final numR = (rec['numero'] ?? '').toString().trim();
                endPag = numR.isNotEmpty ? '${rec['logradouro'].toString().trim()}, $numR' : rec['logradouro'].toString().trim();
              }
              if (cidPag.isEmpty && (rec['municipio'] ?? '').toString().trim().isNotEmpty) cidPag = rec['municipio'].toString().trim();
              if ((rec['uf'] ?? '').toString().trim().isNotEmpty) ufPag = rec['uf'].toString().trim().toUpperCase();
            }
          }
        } catch (_) {}
      }

      if (cepPag.length != 8) {
        final cLow = cidPag.toLowerCase();
        if (cLow.contains('porto belo')) cepPag = '88210000';
        else if (cLow.contains('bombinhas')) cepPag = '88215000';
        else if (cLow.contains('tijucas')) cepPag = '88200000';
        else if (cLow.contains('balne')) cepPag = '88330040';
        else if (cLow.contains('cambori')) cepPag = '88340001';
        else cepPag = '88220000';
      }
      if (cidPag.isEmpty) cidPag = 'Itapema';
      if (ufPag.length != 2) ufPag = 'SC';
      if (endPag.isEmpty) endPag = 'Centro';

      // 1. Autenticacao OAuth2 Sicredi (Pág. 16 do Manual: Sandbox usa 123456789 / teste123; Produção usa Beneficiario+Coop / Codigo de Acesso)
      final urlAuth = '$baseUrl/auth/openapi/token';
      final String userSicredi = ehSandbox ? '123456789' : '${cfg.sicrediBeneficiario.trim()}${cfg.sicrediCooperativa.trim()}';
      final String passSicredi = ehSandbox ? 'teste123' : cfg.sicrediCodigoAcesso.trim();
      final String coopSicredi = ehSandbox ? '6789' : cfg.sicrediCooperativa.trim();
      final String postoSicredi = ehSandbox ? '03' : (cfg.sicrediPosto.trim().isNotEmpty ? (cfg.sicrediPosto.trim() == '01' ? '22' : cfg.sicrediPosto.trim()) : '22');
      final String benSicredi = ehSandbox ? '12345' : (cfg.sicrediBeneficiario.trim().isNotEmpty ? cfg.sicrediBeneficiario.trim() : '06985');
      final bodyAuthStr = 'grant_type=password&username=${Uri.encodeQueryComponent(userSicredi)}&password=${Uri.encodeQueryComponent(passSicredi)}&scope=cobranca';
      final authResp = await http
          .post(
            kIsWeb ? Uri.parse('/api/notaas') : Uri.parse(urlAuth),
            headers: {
              'Content-Type': 'application/x-www-form-urlencoded',
              'x-api-key': cfg.sicrediApiKey.trim(),
              'context': 'COBRANCA',
              if (kIsWeb) 'x-target-url': urlAuth,
            },
            body: bodyAuthStr,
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

      // 2. Registro do Boleto Hibrido no Sicredi (DMI - Duplicata Mercantil por Indicacao + Baixa Automatica 60 dias, igual aos Prints 1-4!)
      final seuNumLimpo = seuNumero.trim().isEmpty ? 'nf001' : (seuNumero.trim().length > 10 ? seuNumero.trim().substring(0, 10) : seuNumero.trim());
      final payloadBoleto = {
        'tipoCobranca': 'HIBRIDO',
        'codigoBeneficiario': benSicredi,
        'especieDocumento': 'DUPLICATA_MERCANTIL_INDICACAO',
        'seuNumero': seuNumLimpo,
        'dataVencimento': vencimentoIso,
        'valor': double.parse(valor.toStringAsFixed(2)),
        'pagador': {
          'tipoPessoa': docLimpo.length > 11 ? 'PESSOA_JURIDICA' : 'PESSOA_FISICA',
          'documento': docLimpo,
          'nome': nomePag.length > 40 ? nomePag.substring(0, 40) : nomePag,
          'endereco': endPag.length > 40 ? endPag.substring(0, 40) : endPag,
          'cidade': cidPag.length > 25 ? cidPag.substring(0, 25) : cidPag,
          'uf': ufPag,
          'cep': cepPag,
        },
      };

      final urlBol = '$baseUrl/cobranca/boleto/v1/boletos';
      final bolResp = await http
          .post(
            kIsWeb ? Uri.parse('/api/notaas') : Uri.parse(urlBol),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $accessToken',
              'x-api-key': cfg.sicrediApiKey.trim(),
              'cooperativa': coopSicredi,
              'posto': postoSicredi,
              if (kIsWeb) 'x-target-url': urlBol,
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
          final urlPdfBol = '$baseUrl/cobranca/boleto/v1/boletos/pdf?linhaDigitavel=${Uri.encodeQueryComponent(linhaDig)}';
          final pdfResp = await http.get(
            kIsWeb ? Uri.parse('/api/notaas') : Uri.parse(urlPdfBol),
            headers: {
              'Authorization': 'Bearer $accessToken',
              'x-api-key': cfg.sicrediApiKey.trim(),
              if (kIsWeb) 'x-target-url': urlPdfBol,
            },
          ).timeout(const Duration(seconds: 20));
          if (pdfResp.statusCode >= 200 && pdfResp.statusCode < 300 && pdfResp.bodyBytes.isNotEmpty) {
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

  static Future<Uint8List?> baixarPdfBoletoSicredi(ConfigFiscalBancaria cfg, String linhaDigitavel) async {
    if (!cfg.temSicredi || linhaDigitavel.trim().isEmpty) return null;
    final bool ehSandbox = cfg.ambiente != 'producao';
    final baseUrl = ehSandbox ? 'https://api-parceiro.sicredi.com.br/sb' : 'https://api-parceiro.sicredi.com.br';
    final String userSicredi = ehSandbox ? '123456789' : '${cfg.sicrediBeneficiario.trim()}${cfg.sicrediCooperativa.trim()}';
    final String passSicredi = ehSandbox ? 'teste123' : cfg.sicrediCodigoAcesso.trim();
    try {
      final urlAuth = '$baseUrl/auth/openapi/token';
      final bodyAuthStr = 'grant_type=password&username=${Uri.encodeQueryComponent(userSicredi)}&password=${Uri.encodeQueryComponent(passSicredi)}&scope=cobranca';
      final authResp = await http
          .post(
            kIsWeb ? Uri.parse('/api/notaas') : Uri.parse(urlAuth),
            headers: {
              'Content-Type': 'application/x-www-form-urlencoded',
              'x-api-key': cfg.sicrediApiKey.trim(),
              'context': 'COBRANCA',
              if (kIsWeb) 'x-target-url': urlAuth,
            },
            body: bodyAuthStr,
          )
          .timeout(const Duration(seconds: 20));
      if (authResp.statusCode < 200 || authResp.statusCode >= 300) return null;
      final tokenJson = jsonDecode(authResp.body);
      final accessToken = (tokenJson['access_token'] ?? '').toString();
      if (accessToken.isEmpty) return null;

      final urlPdf = '$baseUrl/cobranca/boleto/v1/boletos/pdf?linhaDigitavel=${Uri.encodeQueryComponent(linhaDigitavel.trim())}';
      final pdfResp = await http.get(
        kIsWeb ? Uri.parse('/api/notaas') : Uri.parse(urlPdf),
        headers: {
          'Authorization': 'Bearer $accessToken',
          'x-api-key': cfg.sicrediApiKey.trim(),
          if (kIsWeb) 'x-target-url': urlPdf,
        },
      ).timeout(const Duration(seconds: 20));
      if (pdfResp.statusCode >= 200 && pdfResp.statusCode < 300 && pdfResp.bodyBytes.isNotEmpty) {
        return pdfResp.bodyBytes;
      }
    } catch (_) {}
    return null;
  }

  /// Recupera boleto ja cadastrado no Sicredi pelo seuNumero (Pag. 176 do Manual v3.9.1)
  static Future<Map<String, dynamic>?> consultarBoletoPorSeuNumero(
    ConfigFiscalBancaria cfg,
    String seuNumero,
  ) async {
    final snLimpo = seuNumero.trim();
    if (!cfg.temSicredi || snLimpo.isEmpty) return null;
    final bool ehSb = cfg.ambiente != 'producao';
    final baseUrl = ehSb ? 'https://api-parceiro.sicredi.com.br/sb' : 'https://api-parceiro.sicredi.com.br';
    final userSic = ehSb ? '123456789' : '${cfg.sicrediBeneficiario.trim()}${cfg.sicrediCooperativa.trim()}';
    final passSic = ehSb ? 'teste123' : cfg.sicrediCodigoAcesso.trim();
    final coopSic = ehSb ? '6789' : cfg.sicrediCooperativa.trim();
    final postoRaw = cfg.sicrediPosto.trim();
    final postoSic = ehSb ? '03' : ((postoRaw.isNotEmpty && postoRaw != '01') ? postoRaw : '22');
    final benSic = ehSb ? '12345' : (cfg.sicrediBeneficiario.trim().isNotEmpty ? cfg.sicrediBeneficiario.trim() : '06985');

    try {
      final urlAuth = '$baseUrl/auth/openapi/token';
      final bodyAuthStr = 'grant_type=password&username=${Uri.encodeQueryComponent(userSic)}&password=${Uri.encodeQueryComponent(passSic)}&scope=cobranca';
      final authResp = await http.post(
        kIsWeb ? Uri.parse('/api/notaas') : Uri.parse(urlAuth),
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded',
          'x-api-key': cfg.sicrediApiKey.trim(),
          'context': 'COBRANCA',
          if (kIsWeb) 'x-target-url': urlAuth,
        },
        body: bodyAuthStr,
      ).timeout(const Duration(seconds: 12));
      if (authResp.statusCode < 200 || authResp.statusCode >= 300) return null;
      final accessToken = (jsonDecode(authResp.body)['access_token'] ?? '').toString();
      if (accessToken.isEmpty) return null;

      final urlCad = '$baseUrl/cobranca/boleto/v1/boletos/cadastrados?codigoBeneficiario=${Uri.encodeQueryComponent(benSic)}&seuNumero=${Uri.encodeQueryComponent(snLimpo)}';
      final resp = await http.get(
        kIsWeb ? Uri.parse('/api/notaas') : Uri.parse(urlCad),
        headers: {
          'Authorization': 'Bearer $accessToken',
          'x-api-key': cfg.sicrediApiKey.trim(),
          'cooperativa': coopSic,
          'posto': postoSic,
          'Content-Type': 'application/json',
          if (kIsWeb) 'x-target-url': urlCad,
        },
      ).timeout(const Duration(seconds: 12));
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final dec = jsonDecode(resp.body);
        if (dec is List && dec.isNotEmpty && dec.first is Map) {
          return Map<String, dynamic>.from(dec.first as Map);
        }
        if (dec is Map) {
          if (dec['content'] is List && (dec['content'] as List).isNotEmpty && (dec['content'] as List).first is Map) {
            return Map<String, dynamic>.from((dec['content'] as List).first as Map);
          }
          if ((dec['nossoNumero'] ?? dec['linhaDigitavel'] ?? '').toString().trim().isNotEmpty) {
            return Map<String, dynamic>.from(dec);
          }
        }
      }
    } catch (_) {}
    return null;
  }

  /// Varre candidatos de seuNumero na API Sicredi para recuperar boletos emitidos vinculados a NF/OS
  static Future<List<Map<String, dynamic>>> recuperarBoletosOSNoSicredi({
    required ConfigFiscalBancaria cfg,
    String numeroNota = '',
    String numeroOS = '',
    int maxParcelas = 3,
  }) async {
    final List<Map<String, dynamic>> encontrados = [];
    if (!cfg.temSicredi) return encontrados;

    final nfLimpa = numeroNota.trim();
    final bool nfEhUuid = nfLimpa.length >= 25 && nfLimpa.contains('-');
    final nfDig = (!nfEhUuid && nfLimpa.isNotEmpty) ? nfLimpa.replaceAll(RegExp(r'[^0-9A-Za-z]'), '') : '';
    final osDig = numeroOS.replaceAll(RegExp(r'[^0-9]'), '').trim();

    final Set<String> candidatos = {};
    if (nfDig.isNotEmpty) {
      candidatos.add('nf$nfDig');
      for (int i = 1; i <= maxParcelas; i++) {
        candidatos.add('nf$nfDig-$i');
      }
      candidatos.add(nfDig);
    }
    if (osDig.isNotEmpty) {
      for (int i = 1; i <= maxParcelas; i++) {
        candidatos.add('${osDig}P$i');
      }
      candidatos.add(osDig);
    }

    final Set<String> nnVistos = {};
    for (final sn in candidatos) {
      final achado = await consultarBoletoPorSeuNumero(cfg, sn);
      if (achado == null) continue;
      final nn = (achado['nossoNumero'] ?? '').toString().trim();
      final ld = (achado['linhaDigitavel'] ?? '').toString().trim();
      if (nn.isEmpty && ld.isEmpty) continue;
      final chave = nn.isNotEmpty ? nn : ld;
      if (!nnVistos.add(chave)) continue;

      String dtVencBr = (achado['dataVencimento'] ?? '').toString().trim();
      if (dtVencBr.length >= 10 && dtVencBr.contains('-')) {
        final pDt = dtVencBr.substring(0, 10).split('-');
        if (pDt.length == 3) dtVencBr = '${pDt[2]}/${pDt[1]}/${pDt[0]}';
      }
      final sit = (achado['situacao'] ?? '').toString().toUpperCase().trim();
      final bool pago = sit.contains('LIQUIDADO') || sit == 'PAGO';
      encontrados.add({
        'seuNumero': sn,
        'nossoNumero': nn,
        'linhaDigitavel': ld,
        'qrCode': (achado['qrCode'] ?? achado['codigoQrCode'] ?? '').toString().trim(),
        'valorNominal': double.tryParse((achado['valorNominal'] ?? 0).toString()) ?? 0.0,
        'vencimentoBr': dtVencBr,
        'situacao': sit,
        'pago': pago,
      });

      // Se encontrou com 'nf$nfDig' (boleto unico), nao precisa continuar testando '-2', '-3'
      if (sn == 'nf$nfDig') break;
    }
    return encontrados;
  }

    /// Consulta se o boleto foi pago/liquidado conforme Manual API da Cobrança v3.9.1 (Págs. 150 a 162)
  static Future<Map<String, dynamic>?> consultarLiquidacaoBoletoSicredi(
    ConfigFiscalBancaria cfg,
    String nossoNumero,
  ) async {
    final nnLimpo = nossoNumero.replaceAll(RegExp(r'[^0-9]'), '').trim();
    if (!cfg.temSicredi || nnLimpo.isEmpty) {
      return {'sucessoConsulta': false, 'pago': false, 'erroMensagem': 'Credenciais Sicredi ou Nosso Número ausentes.'};
    }

    final modosTeste = cfg.ambiente == 'producao' ? [false, true] : [true, false];
    String ultimoErro = 'Sem resposta da API Sicredi.';

    for (final ehSb in modosTeste) {
      final baseUrl = ehSb ? 'https://api-parceiro.sicredi.com.br/sb' : 'https://api-parceiro.sicredi.com.br';
      final userSic = ehSb ? '123456789' : '${cfg.sicrediBeneficiario.trim()}${cfg.sicrediCooperativa.trim()}';
      final passSic = ehSb ? 'teste123' : cfg.sicrediCodigoAcesso.trim();
      final coopSic = ehSb ? '6789' : cfg.sicrediCooperativa.trim();
      final postoSic = ehSb ? '03' : (cfg.sicrediPosto.trim().isNotEmpty ? (cfg.sicrediPosto.trim() == '01' ? '22' : cfg.sicrediPosto.trim()) : '22');
      final benSic = ehSb ? '12345' : (cfg.sicrediBeneficiario.trim().isNotEmpty ? cfg.sicrediBeneficiario.trim() : '06985');

      try {
        final urlAuth = '$baseUrl/auth/openapi/token';
        final bodyAuthStr = 'grant_type=password&username=${Uri.encodeQueryComponent(userSic)}&password=${Uri.encodeQueryComponent(passSic)}&scope=cobranca';
        final authResp = await http
            .post(
              kIsWeb ? Uri.parse('/api/notaas') : Uri.parse(urlAuth),
              headers: {
                'Content-Type': 'application/x-www-form-urlencoded',
                'x-api-key': cfg.sicrediApiKey.trim(),
                'context': 'COBRANCA',
                if (kIsWeb) 'x-target-url': urlAuth,
              },
              body: bodyAuthStr,
            )
            .timeout(const Duration(seconds: 12));

        if (authResp.statusCode < 200 || authResp.statusCode >= 300) {
          ultimoErro = 'Autenticação Sicredi HTTP ${authResp.statusCode}';
          continue;
        }
        final tokenJson = jsonDecode(authResp.body);
        final accessToken = (tokenJson['access_token'] ?? '').toString();
        if (accessToken.isEmpty) {
          ultimoErro = 'Token OAuth2 Sicredi vazio.';
          continue;
        }

        final urlConsulta = '$baseUrl/cobranca/boleto/v1/boletos?codigoBeneficiario=${Uri.encodeQueryComponent(benSic)}&nossoNumero=${Uri.encodeQueryComponent(nnLimpo)}';

        final resp = await http
            .get(
              kIsWeb ? Uri.parse('/api/notaas') : Uri.parse(urlConsulta),
              headers: {
                'Authorization': 'Bearer $accessToken',
                'x-api-key': cfg.sicrediApiKey.trim(),
                'cooperativa': coopSic,
                'posto': postoSic,
                'Content-Type': 'application/x-www-form-urlencoded',
                if (kIsWeb) 'x-target-url': urlConsulta,
              },
            )
            .timeout(const Duration(seconds: 12));

        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final dec = jsonDecode(resp.body);
          if (dec is Map) {
            final situacao = (dec['situacao'] ?? '').toString().toUpperCase().trim();
            final Map? dadosLiq = dec['dadosLiquidacao'] is Map ? dec['dadosLiquidacao'] as Map : null;
            final bool pago = situacao.contains('LIQUIDADO') || situacao == 'PAGO' || (dadosLiq != null && dadosLiq.isNotEmpty && situacao.isNotEmpty && !situacao.contains('ABERTO'));
            String dtBruta = (dadosLiq?['data'] ?? dec['dataMovimento'] ?? dec['dataPagamento'] ?? '').toString().trim();
            if (dtBruta.length >= 10 && dtBruta.contains('-')) {
              final pDt = dtBruta.substring(0, 10).split('-');
              if (pDt.length == 3) dtBruta = '${pDt[2]}/${pDt[1]}/${pDt[0]}';
            }
            return {
              'sucessoConsulta': true,
              'pago': pago,
              'situacao': situacao.isNotEmpty ? situacao : 'EM_ABERTO',
              'dataPagamento': dtBruta,
              'valorLiquidado': dadosLiq?['valor'] ?? dec['valorLiquidado'] ?? dec['valorNominal'],
              'erroMensagem': '',
            };
          }
        } else {
          ultimoErro = 'Consulta Sicredi HTTP ${resp.statusCode}';
        }
      } catch (e) {
        ultimoErro = 'Falha de conexão Sicredi: $e';
      }
    }
    return {
      'sucessoConsulta': false,
      'pago': false,
      'situacao': 'ERRO_CONSULTA',
      'erroMensagem': ultimoErro,
    };
  }

  /// Cancelamento oficial de NFS-e Nacional via Notaas (POST /api/v1/cancelar)
    static Future<RetornoEmissaoOficial> cancelarNFSeNacionalOficial({
    required ConfigFiscalBancaria cfg,
    required String invoiceId,
    int codigoMotivo = 1,
    String motivo = 'Erro na emissao da nota fiscal',
  }) async {
    final idLimpo = invoiceId.trim();
    if (!cfg.temApiFiscal || idLimpo.isEmpty) {
      return RetornoEmissaoOficial(sucesso: false, mensagem: 'API Key da Notaas ou ID da nota não informado.');
    }
    try {
      const urlCanc = 'https://platform.notaas.com.br/api/v1/cancelar';
      final uri = kIsWeb ? Uri.parse('/api/notaas') : Uri.parse(urlCanc);
      final headers = {
        'Content-Type': 'application/json',
        'x-api-key': cfg.apiFiscalToken.trim(),
        if (kIsWeb) 'x-target-url': urlCanc,
      };
      final body = jsonEncode({
        'invoiceId': idLimpo,
        'codigoMotivo': codigoMotivo,
        'motivo': motivo.trim().isNotEmpty ? motivo.trim() : 'Erro na emissao',
      });
      final resp = await http.post(uri, headers: headers, body: body).timeout(const Duration(seconds: 25));
      if (resp.statusCode >= 200 && resp.statusCode < 300) {
        final String urlStatus = 'https://platform.notaas.com.br/api/v1/invoices/$idLimpo/status';
        final Uri uriSt = kIsWeb ? Uri.parse('/api/notaas') : Uri.parse(urlStatus);
        final Map<String, String> hSt = {'x-api-key': cfg.apiFiscalToken.trim(), if (kIsWeb) 'x-target-url': urlStatus};
        String statusFinal = 'cancelling';
        String erroMsg = '';
        for (int i = 0; i < 8; i++) {
          await Future.delayed(const Duration(milliseconds: 2200));
          try {
            final rSt = await http.get(uriSt, headers: hSt).timeout(const Duration(seconds: 10));
            if (rSt.statusCode >= 200 && rSt.statusCode < 300) {
              final dSt = jsonDecode(rSt.body);
              if (dSt is Map) {
                final stObj = dSt['data'] is Map ? dSt['data'] : dSt;
                statusFinal = (stObj['status'] ?? statusFinal).toString().toLowerCase();
                if (statusFinal == 'cancelled' || statusFinal == 'canceled' || statusFinal == 'cancelada') {
                  return RetornoEmissaoOficial(sucesso: true, mensagem: 'NFS-e Cancelada Oficialmente na Receita / Prefeitura!');
                }
                if (statusFinal == 'error' || statusFinal == 'rejected') {
                  erroMsg = (stObj['errorMessage'] ?? stObj['message'] ?? rSt.body).toString();
                  return RetornoEmissaoOficial(sucesso: false, mensagem: 'Cancelamento rejeitado: $erroMsg');
                }
              }
            }
          } catch (_) {}
        }
        return RetornoEmissaoOficial(sucesso: true, mensagem: 'Solicitação de cancelamento enviada ($statusFinal).');
      } else {
        return RetornoEmissaoOficial(sucesso: false, mensagem: 'Notaas recusou cancelamento (HTTP ${resp.statusCode}): ${resp.body}');
      }
    } catch (e) {
      return RetornoEmissaoOficial(sucesso: false, mensagem: 'Falha ao cancelar NFS-e: $e');
    }
  }

  /// Altera a data de vencimento de boleto registrado no Sicredi (PATCH .../data-vencimento)
  static Future<RetornoEmissaoOficial> alterarVencimentoBoletoSicredi({
    required ConfigFiscalBancaria cfg,
    required String nossoNumero,
    required String novaDataIso,
  }) async {
    final nnLimpo = nossoNumero.replaceAll(RegExp(r'[^0-9]'), '').trim();
    if (!cfg.temSicredi || nnLimpo.isEmpty) {
      return RetornoEmissaoOficial(sucesso: false, mensagem: 'Credenciais Sicredi ou Nosso Número ausentes.');
    }
    final bool ehSb = cfg.ambiente != 'producao';
    final baseUrl = ehSb ? 'https://api-parceiro.sicredi.com.br/sb' : 'https://api-parceiro.sicredi.com.br';
    final userSic = ehSb ? '123456789' : '${cfg.sicrediBeneficiario.trim()}${cfg.sicrediCooperativa.trim()}';
    final passSic = ehSb ? 'teste123' : cfg.sicrediCodigoAcesso.trim();
    final coopSic = ehSb ? '6789' : cfg.sicrediCooperativa.trim();
    final postoSic = ehSb ? '03' : (cfg.sicrediPosto.trim().isNotEmpty ? (cfg.sicrediPosto.trim() == '01' ? '22' : cfg.sicrediPosto.trim()) : '22');
    final benSic = ehSb ? '12345' : (cfg.sicrediBeneficiario.trim().isNotEmpty ? cfg.sicrediBeneficiario.trim() : '06985');

    try {
      final urlAuth = '$baseUrl/auth/openapi/token';
      final bodyAuth = 'grant_type=password&username=${Uri.encodeQueryComponent(userSic)}&password=${Uri.encodeQueryComponent(passSic)}&scope=cobranca';
      final authResp = await http.post(
        kIsWeb ? Uri.parse('/api/notaas') : Uri.parse(urlAuth),
        headers: {'Content-Type': 'application/x-www-form-urlencoded', 'x-api-key': cfg.sicrediApiKey.trim(), 'context': 'COBRANCA', if (kIsWeb) 'x-target-url': urlAuth},
        body: bodyAuth,
      ).timeout(const Duration(seconds: 15));
      if (authResp.statusCode < 200 || authResp.statusCode >= 300) {
        return RetornoEmissaoOficial(sucesso: false, mensagem: 'Erro autenticação Sicredi (HTTP ${authResp.statusCode})');
      }
      final token = (jsonDecode(authResp.body)['access_token'] ?? '').toString();
      final urlPatch = '$baseUrl/cobranca/boleto/v1/boletos/$nnLimpo/data-vencimento';
      final pResp = await http.patch(
        kIsWeb ? Uri.parse('/api/notaas') : Uri.parse(urlPatch),
        headers: {
          'Authorization': 'Bearer $token',
          'x-api-key': cfg.sicrediApiKey.trim(),
          'Content-Type': 'application/json',
          'cooperativa': coopSic,
          'posto': postoSic,
          'codigoBeneficiario': benSic,
          if (kIsWeb) 'x-target-url': urlPatch,
        },
        body: jsonEncode({'dataVencimento': novaDataIso}),
      ).timeout(const Duration(seconds: 20));
      if (pResp.statusCode >= 200 && pResp.statusCode < 300) {
        return RetornoEmissaoOficial(sucesso: true, mensagem: 'Vencimento alterado no Sicredi com sucesso (HTTP ${pResp.statusCode})!');
      } else {
        return RetornoEmissaoOficial(sucesso: false, mensagem: 'Sicredi recusou alteração (HTTP ${pResp.statusCode}): ${pResp.body}');
      }
    } catch (e) {
      return RetornoEmissaoOficial(sucesso: false, mensagem: 'Erro ao alterar vencimento: $e');
    }
  }

  /// Solicita baixa / cancelamento de boleto no Sicredi (PATCH .../baixa)
  static Future<RetornoEmissaoOficial> baixarCancelarBoletoSicredi({
    required ConfigFiscalBancaria cfg,
    required String nossoNumero,
  }) async {
    final nnLimpo = nossoNumero.replaceAll(RegExp(r'[^0-9]'), '').trim();
    if (!cfg.temSicredi || nnLimpo.isEmpty) {
      return RetornoEmissaoOficial(sucesso: false, mensagem: 'Credenciais Sicredi ou Nosso Número ausentes.');
    }
    final bool ehSb = cfg.ambiente != 'producao';
    final baseUrl = ehSb ? 'https://api-parceiro.sicredi.com.br/sb' : 'https://api-parceiro.sicredi.com.br';
    final userSic = ehSb ? '123456789' : '${cfg.sicrediBeneficiario.trim()}${cfg.sicrediCooperativa.trim()}';
    final passSic = ehSb ? 'teste123' : cfg.sicrediCodigoAcesso.trim();
    final coopSic = ehSb ? '6789' : cfg.sicrediCooperativa.trim();
    final postoSic = ehSb ? '03' : (cfg.sicrediPosto.trim().isNotEmpty ? (cfg.sicrediPosto.trim() == '01' ? '22' : cfg.sicrediPosto.trim()) : '22');
    final benSic = ehSb ? '12345' : (cfg.sicrediBeneficiario.trim().isNotEmpty ? cfg.sicrediBeneficiario.trim() : '06985');

    try {
      final urlAuth = '$baseUrl/auth/openapi/token';
      final bodyAuth = 'grant_type=password&username=${Uri.encodeQueryComponent(userSic)}&password=${Uri.encodeQueryComponent(passSic)}&scope=cobranca';
      final authResp = await http.post(
        kIsWeb ? Uri.parse('/api/notaas') : Uri.parse(urlAuth),
        headers: {'Content-Type': 'application/x-www-form-urlencoded', 'x-api-key': cfg.sicrediApiKey.trim(), 'context': 'COBRANCA', if (kIsWeb) 'x-target-url': urlAuth},
        body: bodyAuth,
      ).timeout(const Duration(seconds: 15));
      if (authResp.statusCode < 200 || authResp.statusCode >= 300) {
        return RetornoEmissaoOficial(sucesso: false, mensagem: 'Erro autenticação Sicredi (HTTP ${authResp.statusCode})');
      }
      final token = (jsonDecode(authResp.body)['access_token'] ?? '').toString();
      final urlPatch = '$baseUrl/cobranca/boleto/v1/boletos/$nnLimpo/baixa';
      final pResp = await http.patch(
        kIsWeb ? Uri.parse('/api/notaas') : Uri.parse(urlPatch),
        headers: {
          'Authorization': 'Bearer $token',
          'x-api-key': cfg.sicrediApiKey.trim(),
          'Content-Type': 'application/json',
          'cooperativa': coopSic,
          'posto': postoSic,
          'codigoBeneficiario': benSic,
          if (kIsWeb) 'x-target-url': urlPatch,
        },
        body: '{}',
      ).timeout(const Duration(seconds: 20));
      if (pResp.statusCode >= 200 && pResp.statusCode < 300) {
        return RetornoEmissaoOficial(sucesso: true, mensagem: 'Boleto baixado/cancelado no Sicredi com sucesso!');
      } else {
        return RetornoEmissaoOficial(sucesso: false, mensagem: 'Sicredi recusou baixa (HTTP ${pResp.statusCode}): ${pResp.body}');
      }
    } catch (e) {
      return RetornoEmissaoOficial(sucesso: false, mensagem: 'Erro ao baixar boleto: $e');
    }
  }
}