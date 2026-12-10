import 'package:http/http.dart' as http;
// ============================================================================
// TELA DE CONFIGURACAO OFICIAL: CERTIFICADO DIGITAL A1 + API NFS-e + SICREDI
// lib/screens/config_fiscal_page.dart (ACESSO EXCLUSIVO MASTER)
// ============================================================================
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../app_base.dart';
import '../servico_arquivo.dart';
import '../servico_fiscal_bancario.dart';

class TelaConfigFiscalA1 extends StatefulWidget {
  const TelaConfigFiscalA1({super.key});
  @override
  State<TelaConfigFiscalA1> createState() => _TelaConfigFiscalA1State();
}

class _TelaConfigFiscalA1State extends State<TelaConfigFiscalA1> {
  ConfigFiscalBancaria _cfg = ConfigFiscalBancaria();
  bool _carregando = true;
  bool _salvando = false;
  bool _testando = false;
  bool _ocultarSenha = true;

  final _cnpjC = TextEditingController();
  final _imC = TextEditingController();
  final _codTribC = TextEditingController();
  final _issC = TextEditingController();
  final _pfxSenhaC = TextEditingController();
  final _apiUrlC = TextEditingController();
  final _apiTokenC = TextEditingController();
  final _sicApiKeyC = TextEditingController();
  final _sicCodAcessoC = TextEditingController();
  final _sicCoopC = TextEditingController();
  final _sicPostoC = TextEditingController();
  final _sicBenefC = TextEditingController();

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  Future<void> _carregar() async {
    final c = await ServicoFiscalBancario.carregarConfig();
    _cfg = c;
    _cnpjC.text = c.cnpjPrestador;
    _imC.text = c.inscricaoMunicipal;
    _codTribC.text = c.codigoTributacaoNac;
    _issC.text = c.aliquotaIss.toStringAsFixed(2);
    _pfxSenhaC.text = c.pfxSenha;
    _apiUrlC.text = c.apiFiscalUrl;
    _apiTokenC.text = c.apiFiscalToken;
    _sicApiKeyC.text = c.sicrediApiKey;
    _sicCodAcessoC.text = c.sicrediCodigoAcesso;
    _sicCoopC.text = c.sicrediCooperativa;
    _sicPostoC.text = c.sicrediPosto;
    _sicBenefC.text = c.sicrediBeneficiario;
    if (mounted) setState(() => _carregando = false);
  }

  ConfigFiscalBancaria _montarConfigAtual() {
    return ConfigFiscalBancaria(
      ambiente: _cfg.ambiente,
      cnpjPrestador: _cnpjC.text.trim(),
      inscricaoMunicipal: _imC.text.trim(),
      codigoTributacaoNac: _codTribC.text.trim(),
      aliquotaIss: double.tryParse(_issC.text.replaceAll(',', '.')) ?? 2.67,
      pfxNomeArquivo: _cfg.pfxNomeArquivo,
      pfxBase64: _cfg.pfxBase64,
      pfxSenha: _pfxSenhaC.text.trim(),
      provedorFiscal: _cfg.provedorFiscal,
      apiFiscalUrl: _apiUrlC.text.trim(),
      apiFiscalToken: _apiTokenC.text.trim(),
      sicrediApiKey: _sicApiKeyC.text.trim(),
      sicrediCodigoAcesso: _sicCodAcessoC.text.trim(),
      sicrediCooperativa: _sicCoopC.text.trim(),
      sicrediPosto: _sicPostoC.text.trim(),
      sicrediBeneficiario: _sicBenefC.text.trim(),
    );
  }

  Future<void> _selecionarPfx() async {
    final arq = await ServicoArquivoUniversal.selecionarCertificadoPfx();
    if (arq != null && arq['bytes'] != null) {
      final bytes = arq['bytes'] as Uint8List;
      setState(() {
        _cfg.pfxNomeArquivo = (arq['nome'] ?? 'certificado.pfx').toString();
        _cfg.pfxBase64 = base64Encode(bytes);
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: corVerdeWhats, content: Text('🔐 Certificado "${_cfg.pfxNomeArquivo}" (${bytes.length} bytes) carregado!')),
        );
      }
      return;
    }

    // Fallback para colar Base64 (Mobile)
    final b64C = TextEditingController(text: _cfg.pfxBase64);
    final nomeC = TextEditingController(text: _cfg.pfxNomeArquivo.isNotEmpty ? _cfg.pfxNomeArquivo : 'certificado_a1.pfx');
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (dCtx) => AlertDialog(
        backgroundColor: corCardFundo,
        title: const Text('Importar Certificado A1 (Base64)', style: TextStyle(color: corCianoEletrico, fontSize: 15, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: nomeC, decoration: const InputDecoration(labelText: 'Nome do arquivo (.pfx)', isDense: true)),
            const SizedBox(height: 8),
            TextField(controller: b64C, maxLines: 4, decoration: const InputDecoration(labelText: 'Cole o conteúdo Base64 do .pfx', isDense: true)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dCtx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black),
            onPressed: () {
              setState(() {
                _cfg.pfxNomeArquivo = nomeC.text.trim();
                _cfg.pfxBase64 = b64C.text.trim();
              });
              Navigator.pop(dCtx);
            },
            child: const Text('Importar'),
          ),
        ],
      ),
    );
  }

  Future<void> _salvar() async {
    setState(() => _salvando = true);
    _cfg = _montarConfigAtual();
          await ServicoFiscalBancario.salvarConfig(_cfg);
      // Se houver PFX e token da Notaas, sincroniza o certificado direto na API da Notaas em segundo plano
      if (_cfg.pfxBase64.isNotEmpty && _cfg.pfxSenha.isNotEmpty && _cfg.apiFiscalToken.isNotEmpty) {
        try {
          final uriCert = Uri.parse('https://platform.notaas.com.br/api/v1/org/certificate');
          await http.post(
            uriCert,
            headers: {'Content-Type': 'application/json', 'x-api-key': _cfg.apiFiscalToken.trim()},
            body: jsonEncode({
              'certificateBase64': _cfg.pfxBase64.trim(),
              'password': _cfg.pfxSenha.trim(),
            }),
          ).timeout(const Duration(seconds: 15));
        } catch (_) {}
      }
    if (mounted) {
      setState(() => _salvando = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(backgroundColor: corVerdeWhats, content: Text('✅ Configurações Fiscais A1 e Sicredi salvas!')),
      );
    }
  }

  Future<void> _testarCertificadoEApi() async {
    setState(() => _testando = true);
    final cfgTeste = _montarConfigAtual();
    await ServicoFiscalBancario.salvarConfig(cfgTeste);

    final ret = await ServicoFiscalBancario.emitirNFSeNacionalOficial(
      cfg: cfgTeste,
      clienteNome: 'TESTE HOMOLOGACAO CONDOMINIO',
      clienteDoc: '25454483000125',
      clienteEmail: 'teste@eletroheinzen.com.br',
      discriminacaoServico: 'Teste de homologacao Certificado Digital A1 - Eletro Heinzen',
      valorTotal: 1.00,
      numeroOS: 'OS-TESTE',
    );

    if (!mounted) return;
    setState(() => _testando = false);

    showDialog(
      context: context,
      builder: (dCtx) => AlertDialog(
        backgroundColor: corCardFundo,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: ret.sucesso ? corVerdeWhats : Colors.orangeAccent, width: 1.5),
        ),
        title: Text(
          ret.sucesso ? '✅ Retorno Positivo da API' : '🧪 Retorno do Teste (API / Certificado)',
          style: TextStyle(color: ret.sucesso ? corVerdeWhats : Colors.orangeAccent, fontSize: 15, fontWeight: FontWeight.bold),
        ),
        content: SelectableText(ret.mensagem, style: const TextStyle(color: corTextoClaro, fontSize: 12.5)),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black),
            onPressed: () => Navigator.pop(dCtx),
            child: const Text('Entendi'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          const BannerOSPrime(subtituloTela: 'Configuração Fiscal A1 & Sicredi', exibirBotaoVoltar: true),
          Expanded(
            child: _carregando
                ? const Center(child: CircularProgressIndicator(color: corCianoEletrico))
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // AMBIENTE
                        const Text('AMBIENTE DE TRANSMISSÃO:', style: TextStyle(color: corCianoEletrico, fontSize: 11.5, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          children: [
                            ChoiceChip(
                              label: const Text('🧪 Homologação (Testes)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                              selected: _cfg.ambiente == 'homologacao',
                              selectedColor: Colors.amberAccent,
                              onSelected: (_) => setState(() => _cfg.ambiente = 'homologacao'),
                            ),
                            ChoiceChip(
                              label: const Text('🟢 Produção (Valor Fiscal)', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                              selected: _cfg.ambiente == 'producao',
                              selectedColor: corVerdeWhats,
                              onSelected: (_) => setState(() => _cfg.ambiente = 'producao'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // BLOCO 1: CERTIFICADO DIGITAL A1
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: corCardFundo,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.amberAccent.withOpacity(0.5)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('1. CERTIFICADO DIGITAL e-CNPJ A1 (.PFX)', style: TextStyle(color: Colors.amberAccent, fontSize: 12, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 8),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(color: const Color(0xFF0E1826), borderRadius: BorderRadius.circular(8)),
                                child: Text(
                                  _cfg.pfxBase64.isNotEmpty
                                      ? '🔐 Arquivo carregado: ${_cfg.pfxNomeArquivo}\nTamanho Base64: ${_cfg.pfxBase64.length} caracteres'
                                      : '⚠️ Nenhum arquivo .pfx selecionado ainda.',
                                  style: TextStyle(fontSize: 11.5, color: _cfg.pfxBase64.isNotEmpty ? corVerdeWhats : Colors.grey, fontWeight: FontWeight.bold),
                                ),
                              ),
                              const SizedBox(height: 8),
                              SizedBox(
                                width: double.infinity,
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(backgroundColor: Colors.amberAccent, foregroundColor: Colors.black),
                                  icon: const Icon(Icons.upload_file_rounded, size: 18),
                                  label: Text(_cfg.pfxBase64.isNotEmpty ? 'Substituir Certificado A1 (.pfx)' : 'Selecionar Certificado A1 (.pfx)', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                                  onPressed: _selecionarPfx,
                                ),
                              ),
                              const SizedBox(height: 8),
                              TextField(
                                controller: _pfxSenhaC,
                                obscureText: _ocultarSenha,
                                decoration: InputDecoration(
                                  labelText: 'Senha do Certificado A1 *',
                                  isDense: true,
                                  suffixIcon: IconButton(
                                    icon: Icon(_ocultarSenha ? Icons.visibility : Icons.visibility_off, color: corCianoSuave, size: 18),
                                    onPressed: () => setState(() => _ocultarSenha = !_ocultarSenha),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // BLOCO 2: API FISCAL NFS-e NACIONAL
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: corCardFundo,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: corCianoEletrico.withOpacity(0.5)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('2. API FISCAL NFS-e NACIONAL (nfse.gov.br)', style: TextStyle(color: corCianoEletrico, fontSize: 12, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 8),
                              DropdownButtonFormField<String>(
                                value: ['Notaas', 'Focus NFe', 'Custom API'].contains(_cfg.provedorFiscal) ? _cfg.provedorFiscal : 'Notaas',
                                dropdownColor: corCardFundo,
                                decoration: const InputDecoration(labelText: 'Provedor API Fiscal', isDense: true),
                                items: const [
                                  DropdownMenuItem(value: 'Notaas', child: Text('Notaas (Padrão Nacional • 20 notas/mês grátis)')),
                                  DropdownMenuItem(value: 'Focus NFe', child: Text('Focus NFe (Padrão Nacional)')),
                                  DropdownMenuItem(value: 'Custom API', child: Text('API Própria / Edge Function')),
                                ],
                                onChanged: (v) {
                                  if (v == null) return;
                                  setState(() {
                                    _cfg.provedorFiscal = v;
                                    if (v == 'Notaas') _apiUrlC.text = 'https://platform.notaas.com.br/api/v1/emitir';
                                    if (v == 'Focus NFe') _apiUrlC.text = 'https://homologacao.focusnfe.com.br/v2/nfse';
                                  });
                                },
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(child: TextField(controller: _cnpjC, decoration: const InputDecoration(labelText: 'CNPJ Prestador', isDense: true))),
                                  const SizedBox(width: 8),
                                  Expanded(child: TextField(controller: _imC, decoration: const InputDecoration(labelText: 'Inscrição Municipal', isDense: true))),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(child: TextField(controller: _codTribC, decoration: const InputDecoration(labelText: 'Cód. Tributação Nac.', isDense: true))),
                                  const SizedBox(width: 8),
                                  Expanded(child: TextField(controller: _issC, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Alíquota ISS (%)', isDense: true))),
                                ],
                              ),
                              const SizedBox(height: 8),
                              TextField(controller: _apiUrlC, decoration: const InputDecoration(labelText: 'Endpoint URL da API Fiscal', isDense: true)),
                              const SizedBox(height: 8),
                              TextField(controller: _apiTokenC, decoration: const InputDecoration(labelText: 'Token / API Key Fiscal', isDense: true)),
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(side: const BorderSide(color: corCianoEletrico), foregroundColor: corCianoEletrico),
                                  icon: _testando
                                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: corCianoEletrico, strokeWidth: 2))
                                      : const Icon(Icons.science_outlined, size: 17),
                                  label: const Text('Testar Transmissão com Certificado A1', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                                  onPressed: _testando ? null : _testarCertificadoEApi,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // BLOCO 3: API COBRANCA SICREDI
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: corCardFundo,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: corVerdeWhats.withOpacity(0.5)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('3. API DE COBRANÇA SICREDI (BOLETO HÍBRIDO PIX)', style: TextStyle(color: corVerdeWhats, fontSize: 12, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 8),
                              TextField(controller: _sicApiKeyC, decoration: const InputDecoration(labelText: 'x-api-key (Portal Desenvolvedor Sicredi)', isDense: true)),
                              const SizedBox(height: 8),
                              TextField(controller: _sicCodAcessoC, decoration: const InputDecoration(labelText: 'Código de Acesso (Internet Banking Sicredi)', isDense: true)),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(child: TextField(controller: _sicCoopC, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Cooperativa (4 dig)', isDense: true))),
                                  const SizedBox(width: 6),
                                  Expanded(child: TextField(controller: _sicPostoC, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Posto (2 dig)', isDense: true))),
                                  const SizedBox(width: 6),
                                  Expanded(child: TextField(controller: _sicBenefC, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Beneficiário (5 dig)', isDense: true))),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        SizedBox(
                          width: double.infinity,
                          height: 46,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(backgroundColor: corVerdeWhats, foregroundColor: Colors.white),
                            icon: _salvando
                                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                                : const Icon(Icons.save_rounded, size: 19),
                            label: const Text('SALVAR CONFIGURAÇÕES FISCAIS & SICREDI', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                            onPressed: _salvando ? null : _salvar,
                          ),
                        ),
                        const SizedBox(height: 24),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}