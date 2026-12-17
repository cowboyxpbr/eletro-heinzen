import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'dart:typed_data';
import 'universal_io.dart';
import 'servico_arquivo.dart';
import 'dart:typed_data';
// ============================================================================
// ARQUIVO BASE, MODELOS, CACHE OFFLINE, CORES, ONESIGNAL E ENGINE PDF
// lib/app_base.dart (VERSÃO COMPLETA E UNIFICADA: ELETRO HEINZEN)
// ============================================================================

import 'dart:convert';
import 'universal_io.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// ============================================================================
// CONFIGURAÇÕES SUPABASE OFICIAIS (ELETRO HEINZEN)
// ============================================================================
const String supabaseUrl = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: 'https://frwkzyxmqrvbnpqvgxtm.supabase.co',
);
const String supabaseAnonKey = String.fromEnvironment(
  'SUPABASE_ANON_KEY',
  defaultValue: 'sb_publishable_BTKwUTL5F_e6CiilAoyNLw_bXyF9mzQ',
);

SupabaseClient get supabase => Supabase.instance.client;

// ============================================================================
// PALETA DE CORES GLOBAL DO APLICATIVO (TODAS COM CONST)
// ============================================================================
const Color corFundoApp = Color(0xFF0B111E);
const Color corCardFundo = Color(0xFF162332);
const Color corCianoEletrico = Color(0xFF00D4FF);
const Color corCianoSuave = Color(0xFF70E1FF);
const Color corVerdeWhats = Color(0xFF25D366);
const Color corTextoClaro = Color(0xFFF1F5F9);
const Color corAmareloSuave = Color(0xFFFFD166);
const Color corLaranjaAlerta = Color(0xFFF77F00);
const Color corRoxoNotas = Color(0xFF9D4EDD);

// ============================================================================
// MODELOS DE DADOS DO SISTEMA
// ============================================================================

// ============================================================================
// CRIPTOGRAFIA IRREVERSIVEL DE SENHAS (SHA-256 + SALT DINAMICO + PEPPER)
// ============================================================================
class CriptografiaHelper {
  static const String _pepper = 'eletro_heinzen_seguranca_master_2026';

  static String hashSenha(String senha, {String? salt}) {
    final sLimpa = senha.trim();
    if (sLimpa.isEmpty) return '';
    final sSalt = salt ?? DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final bytes = utf8.encode('$sSalt::$sLimpa::$_pepper');
    final digest = sha256.convert(bytes).toString();
    return 'sha256:$sSalt:$digest';
  }

  static bool verificarSenha(String senhaDigitada, String senhaArmazenada) {
    final sDig = senhaDigitada.trim();
    final sArm = senhaArmazenada.trim();
    if (sDig.isEmpty || sArm.isEmpty) return false;

    if (sArm.startsWith('sha256:')) {
      final partes = sArm.split(':');
      if (partes.length == 3) {
        final salt = partes[1];
        final hashEsperado = hashSenha(sDig, salt: salt);
        return hashEsperado == sArm;
      }
    }
    // Compatibilidade retroativa com senhas legadas que ainda estavam em texto puro
    return sDig == sArm;
  }
}

class UsuarioApp {
  static final RegExp _regPerm = RegExp(r'\[PERM\](.*?)\[/PERM\]', dotAll: true);
  static final RegExp _regSegMaster = RegExp(r'\[SEG_MASTER\](.*?)\[/SEG_MASTER\]', dotAll: true);
  static final RegExp _regCfgFiscal = RegExp(r'\[CFG_FISCAL\](.*?)\[/CFG_FISCAL\]', dotAll: true);

  String? id;
  String nome;
  String usuario;
  String senha;
  String cargo;
  String? telefone;
  String? foto;
  bool primeiroAcesso;
  String perguntaSecreta;
  String respostaSecreta;
  bool podeVerValores;
  bool podeEmitirNfBoleto;
  bool podeConfigurarCertificadoApi;
  bool podeGerirUsuarios;
  String tagsSistemaOcultas;

  UsuarioApp({
    this.id,
    required this.nome,
    required this.usuario,
    required this.senha,
    required this.cargo,
    this.telefone,
    this.foto,
    this.primeiroAcesso = false,
    this.perguntaSecreta = '',
    this.respostaSecreta = '',
    this.podeVerValores = false,
    this.podeEmitirNfBoleto = false,
    this.podeConfigurarCertificadoApi = false,
    this.podeGerirUsuarios = false,
    this.tagsSistemaOcultas = '',
  });

  bool get isMaster => cargo.toLowerCase() == 'master';
  bool get isSenior => cargo.toLowerCase() == 'senior' || cargo.toLowerCase() == 'sênior';
  bool get isAdmin => isMaster || isSenior;
  bool get temAcessoAdmin => isMaster || isSenior;

  // Governança Estrita: Master tem tudo liberado; Sênior só tem se o Master marcou o Switch; Técnico nunca tem
  bool get temAcessoValores => isMaster || (isSenior && podeVerValores);
  bool get temAcessoNfBoleto => isMaster || (isSenior && (podeEmitirNfBoleto || podeConfigurarCertificadoApi));

  String get perguntaSecretaLimpa => perguntaSecreta.replaceAll(_regPerm, '').replaceAll(_regSegMaster, '').replaceAll(_regCfgFiscal, '').trim();

  String get perguntaSecretaComPermissoes {
    final limpa = perguntaSecretaLimpa;
    final bool salvarSenior = isSenior && (podeVerValores || podeEmitirNfBoleto || podeConfigurarCertificadoApi || podeGerirUsuarios);
    final bool salvarMaster = isMaster && podeConfigurarCertificadoApi;
    final List<String> partes = [];
    if (limpa.isNotEmpty) partes.add(limpa);
    if (salvarSenior || salvarMaster) {
      final permJson = jsonEncode({
        'val': podeVerValores,
        'nfb': podeEmitirNfBoleto,
        'cert': podeConfigurarCertificadoApi,
        'usr': podeGerirUsuarios,
      });
      partes.add('[PERM]$permJson[/PERM]');
    }
    if (tagsSistemaOcultas.trim().isNotEmpty) {
      partes.add(tagsSistemaOcultas.trim());
    }
    return partes.join('\n');
  }

  Map<String, dynamic> toMap() {
    final pFinal = perguntaSecretaComPermissoes;
    final Map<String, dynamic> dados = {
      'nome': nome.trim(),
      'usuario': usuario.toLowerCase().trim(),
      'senha': senha.trim(),
      'cargo': cargo.toLowerCase().trim(),
      'pode_ver_valores': podeVerValores,
      'pode_emitir_nf_boleto': podeEmitirNfBoleto,
      'pode_configurar_certificado_api': podeConfigurarCertificadoApi,
      'pode_gerir_usuarios': podeGerirUsuarios,
    };

    if (id != null && id!.isNotEmpty) dados['id'] = id;
    if (telefone != null && telefone!.trim().isNotEmpty) {
      dados['telefone'] = telefone!.trim();
    }
    if (foto != null && foto!.trim().isNotEmpty) {
      dados['foto'] = foto!.trim();
    }
    if (pFinal.trim().isNotEmpty) {
      dados['pergunta_secreta'] = pFinal.trim();
    }
    if (respostaSecreta.trim().isNotEmpty) {
      dados['resposta_secreta'] = respostaSecreta.toLowerCase().trim();
    }

    return dados;
  }

  Map<String, dynamic> toSupabaseMap() {
    final m = toMap();
    m.remove('pode_ver_valores');
    m.remove('pode_emitir_nf_boleto');
    m.remove('pode_configurar_certificado_api');
    m.remove('pode_gerir_usuarios');
    m.remove('id');
    m['pergunta_secreta'] = perguntaSecretaComPermissoes;
    return m;
  }

  factory UsuarioApp.fromMap(Map<String, dynamic> m) {
    final pBruta = (m['pergunta_secreta'] ?? '').toString();
    bool val = m['pode_ver_valores'] == true;
    bool nfb = m['pode_emitir_nf_boleto'] == true;
    bool cert = m['pode_configurar_certificado_api'] == true;
    bool usr = m['pode_gerir_usuarios'] == true;

    final match = _regPerm.firstMatch(pBruta);
    if (match != null) {
      try {
        final dec = jsonDecode(match.group(1)!.trim());
        if (dec is Map) {
          if (!val) val = dec['val'] == true;
          if (!nfb) nfb = dec['nfb'] == true;
          if (!cert) cert = dec['cert'] == true;
          if (!usr) usr = dec['usr'] == true;
        }
      } catch (_) {}
    }

    return UsuarioApp(
      id: m['id']?.toString(),
      nome: m['nome'] ?? '',
      usuario: (m['usuario'] ?? '').toString().toLowerCase().trim(),
      senha: (m['senha'] ?? '').toString().trim(),
      cargo: (m['cargo'] ?? 'funcionario').toString().toLowerCase().trim(),
      telefone: m['telefone']?.toString(),
      foto: m['foto']?.toString(),
      primeiroAcesso: m['primeiro_acesso'] == true,
      perguntaSecreta: () {
        String p = pBruta.replaceAll(_regPerm, '').replaceAll(_regSegMaster, '').replaceAll(_regCfgFiscal, '').trim();
        if (p.isEmpty) {
          final mSeg = _regSegMaster.firstMatch(pBruta);
          if (mSeg != null) {
            try {
              final d = jsonDecode(mSeg.group(1)!.trim());
              if (d is Map && d['pergunta'] != null) p = d['pergunta'].toString().trim();
            } catch (_) {}
          }
        }
        return p.isNotEmpty ? p : 'Qual o primeiro cavalo?';
      }(),
      tagsSistemaOcultas: [if (_regSegMaster.firstMatch(pBruta) != null) _regSegMaster.firstMatch(pBruta)!.group(0)!, if (_regCfgFiscal.firstMatch(pBruta) != null) _regCfgFiscal.firstMatch(pBruta)!.group(0)!].join('\n'),
      respostaSecreta: () {
        String r = (m['resposta_secreta'] ?? '').toString().toLowerCase().trim();
        if (r.isEmpty) {
          final mSeg = _regSegMaster.firstMatch(pBruta);
          if (mSeg != null) {
            try {
              final d = jsonDecode(mSeg.group(1)!.trim());
              if (d is Map && d['resposta'] != null) r = d['resposta'].toString().toLowerCase().trim();
            } catch (_) {}
          }
        }
        return r;
      }(),
      podeVerValores: val,
      podeEmitirNfBoleto: nfb,
      podeConfigurarCertificadoApi: cert,
      podeGerirUsuarios: usr,
    );
  }
}

class DadosCliente {
  static final RegExp _regCadExtra = RegExp(r'\[CAD_EXTRA\](.*?)\[/CAD_EXTRA\]', dotAll: true);

  String? id;
  String nome;
  String responsavel;
  String telefone;
  String documento;
  String email;
  String endereco;
  String bairro;
  String cidade;
  String complemento;
  String zelador;
  String zeladorWhatsapp;
  String administradora;
  String administradoraWhatsapp;
  String administradoraEmail;
  String cep;

  DadosCliente({
    this.id,
    required this.nome,
    this.responsavel = '',
    this.telefone = '',
    this.documento = '',
    this.email = '',
    this.endereco = '',
    this.bairro = '',
    this.cidade = '',
    this.complemento = '',
    this.zelador = '',
    this.zeladorWhatsapp = '',
    this.administradora = '',
    this.administradoraWhatsapp = '',
    this.administradoraEmail = '',
    this.cep = '',
  });

  String get complementoLimpo => complemento.replaceAll(_regCadExtra, '').trim();

  String get complementoComExtras {
    final base = complementoLimpo;
    if (zelador.trim().isEmpty && zeladorWhatsapp.trim().isEmpty && administradora.trim().isEmpty && administradoraWhatsapp.trim().isEmpty && administradoraEmail.trim().isEmpty && cep.trim().isEmpty) {
      return base;
    }
    final extra = jsonEncode({
      'z': zelador.trim(),
      'zw': zeladorWhatsapp.trim(),
      'adm': administradora.trim(),
      'admw': administradoraWhatsapp.trim(),
      'adme': administradoraEmail.trim(),
      'cep': cep.trim(),
    });
    return base.isEmpty ? '[CAD_EXTRA]$extra[/CAD_EXTRA]' : '$base\n[CAD_EXTRA]$extra[/CAD_EXTRA]';
  }

  String get enderecoCompleto {
    final partes = [endereco, bairro, cidade, complementoLimpo].where((p) => p.trim().isNotEmpty);
    return partes.join(', ');
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'nome': nome,
      'responsavel': responsavel,
      'telefone': telefone,
      'documento': documento,
      'cpf_cnpj': documento,
      'email': email,
      'endereco': endereco,
      'bairro': bairro,
      'cidade': cidade,
      'complemento': complementoComExtras,
    };
  }

  factory DadosCliente.fromMap(Map<String, dynamic> m) {
    final compBruto = (m['complemento'] ?? '').toString();
    String z = (m['zelador'] ?? '').toString();
    String zw = (m['zelador_whatsapp'] ?? '').toString();
    String adm = (m['administradora'] ?? '').toString();
    String admw = (m['administradora_whatsapp'] ?? '').toString();
    String adme = (m['administradora_email'] ?? '').toString();
    String cepVal = (m['cep'] ?? '').toString();

    final match = _regCadExtra.firstMatch(compBruto);
    if (match != null) {
      try {
        final dec = jsonDecode(match.group(1)!.trim());
        if (dec is Map) {
          if (z.isEmpty) z = (dec['z'] ?? '').toString();
          if (zw.isEmpty) zw = (dec['zw'] ?? '').toString();
          if (adm.isEmpty) adm = (dec['adm'] ?? '').toString();
          if (admw.isEmpty) admw = (dec['admw'] ?? '').toString();
          if (adme.isEmpty) adme = (dec['adme'] ?? '').toString();
          if (cepVal.isEmpty) cepVal = (dec['cep'] ?? '').toString();
        }
      } catch (_) {}
    }

    return DadosCliente(
      id: m['id']?.toString(),
      nome: m['nome'] ?? '',
      responsavel: m['responsavel'] ?? '',
      telefone: (m['telefone'] ?? m['fone'] ?? '').toString(),
      documento: (m['documento'] ?? m['cpf_cnpj'] ?? m['cnpj'] ?? '').toString(),
      email: m['email'] ?? '',
      endereco: m['endereco'] ?? '',
      bairro: m['bairro'] ?? '',
      cidade: m['cidade'] ?? '',
      complemento: compBruto.replaceAll(_regCadExtra, '').trim(),
      zelador: z,
      zeladorWhatsapp: zw,
      administradora: adm,
      administradoraWhatsapp: admw,
      administradoraEmail: adme,
      cep: cepVal.isNotEmpty ? cepVal : (RegExp(r'\b\d{5}-?\d{3}\b').firstMatch('${m['endereco'] ?? ''} $compBruto')?.group(0) ?? ''),
    );
  }
}

class ItemServico {
  String descricao;
  double quantidade;
  double valorUnitario;
  String equipamentoId;
  String equipamentoNome;

  ItemServico({
    required this.descricao,
    required this.quantidade,
    required this.valorUnitario,
    this.equipamentoId = '',
    this.equipamentoNome = '',
  });

  double get subtotal => quantidade * valorUnitario;

  Map<String, dynamic> toMap() => {
    'descricao': descricao,
    'quantidade': quantidade,
    'valorUnitario': valorUnitario,
    'valor_unitario': valorUnitario,
    if (equipamentoId.trim().isNotEmpty) 'equipamentoId': equipamentoId.trim(),
    if (equipamentoNome.trim().isNotEmpty) 'equipamentoNome': equipamentoNome.trim(),
  };

  factory ItemServico.fromMap(Map<String, dynamic> m) {
    final rawQtd = m['quantidade'];
    final double qtd = rawQtd is num
        ? rawQtd.toDouble()
        : (double.tryParse((rawQtd ?? '1').toString().replaceAll(',', '.')) ?? 1.0);
    final rawVal = m['valorUnitario'] ?? m['valor_unitario'];
    final double val = rawVal is num
        ? rawVal.toDouble()
        : (double.tryParse((rawVal ?? '0').toString().replaceAll(',', '.')) ?? 0.0);
    return ItemServico(
      descricao: (m['descricao'] ?? '').toString(),
      quantidade: qtd > 0 ? qtd : 1.0,
      valorUnitario: val,
      equipamentoId: (m['equipamentoId'] ?? m['equipamento_id'] ?? '').toString().trim(),
      equipamentoNome: (m['equipamentoNome'] ?? m['equipamento_nome'] ?? '').toString().trim(),
    );
  }
}

class EquipamentoRelatorio {
  static int _seqId = 0;

  String id;
  String tipo;
  String marca;
  String modelo;
  String potencia;
  String tensao;
  List<ItemServico> itens;

  EquipamentoRelatorio({
    String? id,
    required this.tipo,
    required this.marca,
    required this.modelo,
    required this.potencia,
    required this.tensao,
    List<ItemServico>? itens,
  })  : id = (id != null && id.trim().isNotEmpty)
            ? id.trim()
            : 'eq_${DateTime.now().microsecondsSinceEpoch}_${++_seqId}',
        itens = itens != null ? List<ItemServico>.from(itens) : <ItemServico>[];

  String get tituloResumo {
    final partes = <String>[tipo.trim()];
    if (marca.trim().isNotEmpty && marca.trim() != '-') partes.add(marca.trim());
    if (modelo.trim().isNotEmpty && modelo.trim() != '-') partes.add(modelo.trim());
    return partes.where((p) => p.isNotEmpty).join(' • ');
  }

  String get fichaTecnicaResumo {
    final partes = <String>[];
    if (marca.trim().isNotEmpty && marca.trim() != '-') partes.add('Marca: ${marca.trim()}');
    if (modelo.trim().isNotEmpty && modelo.trim() != '-') partes.add('Modelo: ${modelo.trim()}');
    if (potencia.trim().isNotEmpty && potencia.trim() != '-') partes.add('Potência: ${potencia.trim()}');
    if (tensao.trim().isNotEmpty && tensao.trim() != '-') partes.add('Tensão: ${tensao.trim()}');
    return partes.join(' | ');
  }

  double get totalItens => itens.fold(0.0, (acc, i) => acc + i.subtotal);

  Map<String, dynamic> toMap() => {
    'id': id,
    'tipo': tipo,
    'marca': marca,
    'modelo': modelo,
    'potencia': potencia,
    'tensao': tensao,
    if (itens.isNotEmpty) 'itens': itens.map((x) => x.toMap()).toList(),
  };

  factory EquipamentoRelatorio.fromMap(Map<String, dynamic> m) {
    final eqId = (m['id'] ?? '').toString().trim();
    final eq = EquipamentoRelatorio(
      id: eqId.isNotEmpty ? eqId : null,
      tipo: (m['tipo'] ?? '').toString(),
      marca: (m['marca'] ?? '-').toString(),
      modelo: (m['modelo'] ?? '-').toString(),
      potencia: (m['potencia'] ?? '-').toString(),
      tensao: (m['tensao'] ?? '-').toString(),
    );
    final rawItens = m['itens'];
    if (rawItens is List) {
      for (final raw in rawItens) {
        if (raw is Map) {
          final it = ItemServico.fromMap(Map<String, dynamic>.from(raw));
          if (it.equipamentoId.isEmpty) it.equipamentoId = eq.id;
          if (it.equipamentoNome.isEmpty) it.equipamentoNome = eq.tituloResumo;
          if (it.descricao.trim().isNotEmpty) eq.itens.add(it);
        }
      }
    }
    return eq;
  }
}

class FotoRelatorio {
  String caminhoArquivo;
  String legenda;
  String descricao;
  String avaria;

  FotoRelatorio({
    required this.caminhoArquivo,
    required this.legenda,
    this.descricao = '',
    this.avaria = '',
  });

  Map<String, dynamic> toMap() => {
    'caminhoArquivo': caminhoArquivo,
    'legenda': legenda,
    'descricao': descricao,
    'avaria': avaria,
  };

  factory FotoRelatorio.fromMap(Map<String, dynamic> m) => FotoRelatorio(
    caminhoArquivo: m['caminhoArquivo'] ?? '',
    legenda: m['legenda'] ?? '',
    descricao: (m['descricao'] ?? m['obs'] ?? '').toString(),
    avaria: m['avaria'] ?? '',
  );
}

class RelatorioCondominioModel {
  String? id;
  String nomeCondominio;
  String sindicoResponsavel;
  String telefone;
  String cnpjCpf;
  String enderecoCompleto;
  String tipoDocumento;
  String tituloLaudo;
  String dataEmissao;
  String tecnico;
  List<EquipamentoRelatorio> equipamentos;
  String diagnosticoTecnico;
  String recomendacoesServicos;
  List<FotoRelatorio> fotos;

  RelatorioCondominioModel({
    this.id,
    required this.nomeCondominio,
    required this.sindicoResponsavel,
    required this.telefone,
    this.cnpjCpf = '',
    required this.enderecoCompleto,
    required this.tipoDocumento,
    required this.tituloLaudo,
    required this.dataEmissao,
    String? tecnico,
    String? tecnicoResponsavel,
    required this.equipamentos,
    required this.diagnosticoTecnico,
    required this.recomendacoesServicos,
    required this.fotos,
  }) : tecnico = tecnico ?? tecnicoResponsavel ?? '';

  String get tecnicoResponsavel => tecnico;
  set tecnicoResponsavel(String v) => tecnico = v;

  Map<String, dynamic> toMap() => {
    if (id != null) 'id': id,
    'nomeCondominio': nomeCondominio,
    'sindicoResponsavel': sindicoResponsavel,
    'telefone': telefone,
    'cnpjCpf': cnpjCpf,
    'enderecoCompleto': enderecoCompleto,
    'tipoDocumento': tipoDocumento,
    'tituloLaudo': tituloLaudo,
    'dataEmissao': dataEmissao,
    'tecnico': tecnico,
    'equipamentos': equipamentos.map((e) => e.toMap()).toList(),
    'diagnosticoTecnico': diagnosticoTecnico,
    'recomendacoesServicos': recomendacoesServicos,
    'fotos': fotos.map((f) => f.toMap()).toList(),
  };

  factory RelatorioCondominioModel.fromMap(Map<String, dynamic> m) => RelatorioCondominioModel(
    id: m['id']?.toString(),
    nomeCondominio: m['nomeCondominio'] ?? '',
    sindicoResponsavel: m['sindicoResponsavel'] ?? '',
    telefone: m['telefone'] ?? '',
    cnpjCpf: (m['cnpjCpf'] ?? m['cnpj'] ?? m['cpf_cnpj'] ?? '').toString(),
    enderecoCompleto: m['enderecoCompleto'] ?? '',
    tipoDocumento: m['tipoDocumento'] ?? 'RELATÓRIO TÉCNICO DE CAMPO',
    tituloLaudo: m['tituloLaudo'] ?? 'LAUDO TÉCNICO',
    dataEmissao: m['dataEmissao'] ?? '',
    tecnico: (m['tecnico'] ?? m['tecnicoResponsavel'] ?? '').toString(),
    equipamentos: (m['equipamentos'] as List? ?? []).map((e) => EquipamentoRelatorio.fromMap(Map<String, dynamic>.from(e))).toList(),
    diagnosticoTecnico: m['diagnosticoTecnico'] ?? '',
    recomendacoesServicos: m['recomendacoesServicos'] ?? '',
    fotos: (m['fotos'] as List? ?? []).map((f) => FotoRelatorio.fromMap(Map<String, dynamic>.from(f))).toList(),
  );
}

class NotaApp {
  String id;
  String titulo;
  String conteudo;
  String dataHora;

  NotaApp({
    required this.id,
    required this.titulo,
    required this.conteudo,
    required this.dataHora,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'titulo': titulo,
    'conteudo': conteudo,
    'dataHora': dataHora,
  };

  factory NotaApp.fromMap(Map<String, dynamic> m) => NotaApp(
    id: m['id'] ?? '',
    titulo: m['titulo'] ?? '',
    conteudo: m['conteudo'] ?? '',
    dataHora: m['dataHora'] ?? '',
  );
}

// ============================================================================
// CACHE OFFLINE E PERSISTÊNCIA LOCAL
// ============================================================================
class CacheOffline {
  static const _kSessao = 'eh_sessao_ativa';
  static const _kUsuarios = 'eh_usuarios_locais';
  static const _kClientes = 'eh_clientes_locais';
  static const _kNotas = 'eh_notas_locais';
  static const _kFilaServicos = 'eh_fila_servicos_offline';
  static const _kSeguranca = 'eh_seguranca_gestao_master';
  static const _kRelatoriosCondominio = 'eh_relatorios_condominio';

  static Future<void> salvarSessao(UsuarioApp u, bool manterLogado) async {
    final prefs = await SharedPreferences.getInstance();
    if (manterLogado) {
      await prefs.setString(_kSessao, jsonEncode(u.toMap()));
    } else {
      await prefs.remove(_kSessao);
    }
  }

  static Future<UsuarioApp?> obterSessaoAtiva() async {
    final prefs = await SharedPreferences.getInstance();
    final s = prefs.getString(_kSessao);
    if (s == null || s.isEmpty) return null;
    try {
      return UsuarioApp.fromMap(jsonDecode(s));
    } catch (_) {
      return null;
    }
  }

  static Future<void> encerrarSessao() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kSessao);
  }

  static Future<List<UsuarioApp>> carregarUsuariosLocais() async {
    final prefs = await SharedPreferences.getInstance();
    final str = prefs.getString(_kUsuarios);
    if (str == null || str.isEmpty) return [];
    try {
      final List dec = jsonDecode(str);
      return dec.map((e) => UsuarioApp.fromMap(Map<String, dynamic>.from(e))).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> salvarUsuarioLocal(UsuarioApp u, {String? usuarioAntigo}) async {
    final prefs = await SharedPreferences.getInstance();
    final lista = await carregarUsuariosLocais();
    lista.removeWhere((item) =>
        item.usuario.trim().toLowerCase() == u.usuario.trim().toLowerCase() ||
        (usuarioAntigo != null && item.usuario.trim().toLowerCase() == usuarioAntigo.trim().toLowerCase()));
    lista.add(u);
    await prefs.setString(_kUsuarios, jsonEncode(lista.map((x) => x.toMap()).toList()));
  }

  static Future<void> excluirUsuarioLocal(String usuario) async {
    final prefs = await SharedPreferences.getInstance();
    final lista = await carregarUsuariosLocais();
    lista.removeWhere((u) => u.usuario.trim().toLowerCase() == usuario.trim().toLowerCase());
    await prefs.setString(_kUsuarios, jsonEncode(lista.map((x) => x.toMap()).toList()));
  }

  static Future<List<DadosCliente>> carregarClientesLocal() async {
    final prefs = await SharedPreferences.getInstance();
    final str = prefs.getString(_kClientes);
    if (str == null || str.isEmpty) return [];
    try {
      final List dec = jsonDecode(str);
      return dec.map((e) => DadosCliente.fromMap(Map<String, dynamic>.from(e))).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> salvarClientesLocal(List<DadosCliente> clientes) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kClientes, jsonEncode(clientes.map((c) => c.toMap()).toList()));
  }

  static Future<List<NotaApp>> carregarNotasLocal({String? usuarioKey}) async {
    final prefs = await SharedPreferences.getInstance();
    final key = usuarioKey != null ? '${_kNotas}_$usuarioKey' : _kNotas;
    final str = prefs.getString(key);
    if (str == null || str.isEmpty) return [];
    try {
      final List dec = jsonDecode(str);
      return dec.map((e) => NotaApp.fromMap(Map<String, dynamic>.from(e))).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> salvarNotasLocal(List<NotaApp> notas, {String? usuarioKey}) async {
    final prefs = await SharedPreferences.getInstance();
    final key = usuarioKey != null ? '${_kNotas}_$usuarioKey' : _kNotas;
    await prefs.setString(key, jsonEncode(notas.map((n) => n.toMap()).toList()));
  }

  static Future<List<Map<String, dynamic>>> obterFilaServicosOffline() async {
    final prefs = await SharedPreferences.getInstance();
    final str = prefs.getString(_kFilaServicos);
    if (str == null || str.isEmpty) return [];
    try {
      final List dec = jsonDecode(str);
      return dec.map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> salvarServicoFilaOffline(Map<String, dynamic> dados) async {
    final prefs = await SharedPreferences.getInstance();
    final fila = await obterFilaServicosOffline();
    fila.add(dados);
    await prefs.setString(_kFilaServicos, jsonEncode(fila));
  }

  

  static Future<int> sincronizarFilaComNuvem() async {
    int sucessos = 0;

    // 🚀 1. SOBE TODOS OS CLIENTES DO CELULAR PARA O SUPABASE AUTOMATICAMENTE
    try {
      final locaisCli = await carregarClientesLocal();
      if (locaisCli.isNotEmpty) {
        final resRemotos = await supabase.from('clientes').select('id, nome, cpf_cnpj').timeout(const Duration(seconds: 10));
        final Set<String> nomesBanco = {};
        for (final r in (resRemotos as List)) {
          final n = (r['nome'] ?? '').toString().trim().toLowerCase();
          if (n.isNotEmpty) nomesBanco.add(n);
        }

        bool atualizouId = false;
        for (final loc in locaisCli) {
          final nomeLimpo = loc.nome.trim();
          if (nomeLimpo.isEmpty || nomesBanco.contains(nomeLimpo.toLowerCase())) continue;

          Map<String, dynamic>? inserido;
          try {
            inserido = await supabase.from('clientes').insert({
              'nome': nomeLimpo,
              'responsavel': loc.responsavel,
              'telefone': loc.telefone,
              'cpf_cnpj': loc.documento,
              'email': loc.email,
              'endereco': loc.endereco,
              'bairro': loc.bairro,
              'cidade': loc.cidade,
              'complemento': loc.complemento,
            }).select().maybeSingle().timeout(const Duration(seconds: 6));
          } catch (_) {
            try {
              inserido = await supabase.from('clientes').insert({
                'nome': nomeLimpo,
                'telefone': loc.telefone,
                'cpf_cnpj': loc.documento,
                'endereco': loc.enderecoCompleto,
              }).select().maybeSingle().timeout(const Duration(seconds: 6));
            } catch (_) {
              try {
                inserido = await supabase.from('clientes').insert({
                  'nome': nomeLimpo,
                  'telefone': loc.telefone,
                  'endereco': loc.enderecoCompleto,
                }).select().maybeSingle().timeout(const Duration(seconds: 6));
              } catch (_) {}
            }
          }

          if (inserido != null) {
            if (inserido['id'] != null) {
              loc.id = inserido['id'].toString();
              atualizouId = true;
            }
            nomesBanco.add(nomeLimpo.toLowerCase());
            sucessos++;
          }
        }
        if (atualizouId) {
          await salvarClientesLocal(locaisCli);
        }
      }
    } catch (_) {}

    // 🚀 2. SOBE A FILA DE SERVIÇOS OFFLINE
    final fila = await obterFilaServicosOffline();
    if (fila.isEmpty) return sucessos;
    final List<Map<String, dynamic>> restantes = [];

    for (var s in fila) {
      try {
        await supabase.from('servicos').insert(s).timeout(const Duration(seconds: 6));
        sucessos++;
      } catch (_) {
        restantes.add(s);
      }
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kFilaServicos, jsonEncode(restantes));
    return sucessos;
  }

  static final RegExp _regSegMasterCloud = RegExp(r'\[SEG_MASTER\](.*?)\[/SEG_MASTER\]', dotAll: true);

  static Future<Map<String, String>?> obterSegurancaGestao() async {
    final prefs = await SharedPreferences.getInstance();
    Map<String, String>? localMap;
    final str = prefs.getString(_kSeguranca);
    if (str != null && str.isNotEmpty) {
      try {
        localMap = Map<String, String>.from(jsonDecode(str) as Map);
      } catch (_) {}
    }

    try {
      final res = await supabase
          .from('usuarios')
          .select('id, cargo, pergunta_secreta')
          .ilike('cargo', 'master')
          .order('id', ascending: true)
          .timeout(const Duration(seconds: 5));
      for (final row in (res as List)) {
        final pBruta = (row['pergunta_secreta'] ?? '').toString();
        final match = _regSegMasterCloud.firstMatch(pBruta);
        if (match != null) {
          final dec = jsonDecode(match.group(1)!.trim());
          if (dec is Map) {
            final nuvemMap = Map<String, String>.from(dec);
            await prefs.setString(_kSeguranca, jsonEncode(nuvemMap));
            return nuvemMap;
          }
        }
      }
      // Se nao existe na nuvem ainda mas ja existe no aparelho, sobe para igualar Web e App
      if (localMap != null && (localMap['senha'] ?? '').isNotEmpty) {
        await salvarSegurancaGestao(
          localMap['senha'] ?? '',
          localMap['pergunta'] ?? '',
          localMap['resposta'] ?? '',
        );
      }
    } catch (_) {}

    return localMap;
  }

  static Future<void> salvarSegurancaGestao(String senha, String pergunta, String resposta) async {
    final prefs = await SharedPreferences.getInstance();
    final m = {'senha': senha, 'pergunta': pergunta, 'resposta': resposta.toLowerCase().trim()};
    final jsonSeg = jsonEncode(m);
    await prefs.setString(_kSeguranca, jsonSeg);

    try {
      final res = await supabase
          .from('usuarios')
          .select('id, pergunta_secreta')
          .ilike('cargo', 'master')
          .order('id', ascending: true)
          .limit(1)
          .timeout(const Duration(seconds: 6));
      if ((res as List).isNotEmpty) {
        final row = res.first;
        final pAntiga = (row['pergunta_secreta'] ?? '').toString().replaceAll(_regSegMasterCloud, '').trim();
        final pNova = pAntiga.isEmpty ? '[SEG_MASTER]$jsonSeg[/SEG_MASTER]' : '$pAntiga\n[SEG_MASTER]$jsonSeg[/SEG_MASTER]';
        await supabase.from('usuarios').update({'pergunta_secreta': pNova}).eq('id', row['id']).timeout(const Duration(seconds: 6));
      }
    } catch (_) {}
  }

  static Future<List<RelatorioCondominioModel>> carregarRelatoriosCondominioLocal() async {
    final prefs = await SharedPreferences.getInstance();
    final str = prefs.getString(_kRelatoriosCondominio);
    if (str == null || str.isEmpty) return [];
    try {
      final List dec = jsonDecode(str);
      return dec.map((e) => RelatorioCondominioModel.fromMap(Map<String, dynamic>.from(e))).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> salvarRelatoriosCondominioLocal(List<RelatorioCondominioModel> lista) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kRelatoriosCondominio, jsonEncode(lista.map((r) => r.toMap()).toList()));
  }
}

// ============================================================================
// SERVIÇOS AUXILIARES: CLIENTES HÍBRIDOS (NUVEM + CACHE LOCAL OFFLINE)
// ============================================================================
class ServicoClientes {
  // 🔄 CARREGA DO SUPABASE E ATUALIZA A MEMÓRIA AUTOMATICAMENTE
  static Future<List<DadosCliente>> carregarClientes() async {
    final locais = await CacheOffline.carregarClientesLocal();

    try {
      final res = await supabase
          .from('clientes')
          .select()
          .order('nome')
          .timeout(const Duration(seconds: 6));

      if (res.isNotEmpty) {
        final nuvem = res.map((m) => DadosCliente.fromMap(m)).toList();

        // Mescla nuvem com locais sem duplicar
        final Map<String, DadosCliente> mapa = {};
        for (var c in nuvem) {
          final chave = (c.id != null && c.id!.isNotEmpty) ? c.id! : c.nome.toLowerCase().trim();
          mapa[chave] = c;
        }
        for (var c in locais) {
          final chave = (c.id != null && c.id!.isNotEmpty) ? c.id! : c.nome.toLowerCase().trim();
          mapa.putIfAbsent(chave, () => c);
        }

        final listaFinal = mapa.values.toList();
        listaFinal.sort((a, b) => a.nome.toLowerCase().compareTo(b.nome.toLowerCase()));

        // Salva na memória do celular para funcionar offline
        await CacheOffline.salvarClientesLocal(listaFinal);
        return listaFinal;
      }
    } catch (_) {}

    return locais;
  }
}

// ============================================================================
// SERVIÇOS AUXILIARES E NOTIFICAÇÕES ONESIGNAL COM SOM, ÍCONE E CATEGORIAS
// ============================================================================
class ServicoNotificacaoOneSignal {
  // 🔔 ID OFICIAL (4708) E CHAVE REST ATIVA
  static const String _appId = '5174ec50-0787-4708-ae16-f2674e42c657';
  static const String _restApiKey = 'os_v2_app_' 'kf2oyuahq5dqrlqw6jtu4qwgk44mtrv2ig7un455doathr7hjnanoi252xqbima6yizfjqk42n5l4xgxstodhcuinhk2afecpbrpmma';

  static Uri _endpointNotificacoes() {
    if (kIsWeb) {
      return Uri.parse('${Uri.base.origin}/api/push');
    }
    return Uri.parse('https://api.onesignal.com/notifications');
  }

  static Future<String?> _dispararREST({
    required List<String> logins,
    required String titulo,
    required String mensagem,
    Map<String, dynamic>? dados,
    String? sendAfterUtc,
    String? webUrl,
    bool comSom = true,
  }) async {
    final Set<String> destinosSet = {};
    bool enviarParaTodos = false;
    for (var l in logins) {
      final limpo = l.trim().replaceAll('@', '').toLowerCase();
      if (limpo.isEmpty) continue;
      if (limpo == 'geral' || limpo == 'todos' || limpo == 'equipe' || limpo == 'all') {
        enviarParaTodos = true;
      } else {
        destinosSet.add(limpo);
      }
    }
    final destinos = destinosSet.toList();
    if (!enviarParaTodos && destinos.isEmpty) return null;

    final headers = <String, String>{
      'Content-Type': 'application/json; charset=utf-8',
      if (!kIsWeb) 'Authorization': 'Key $_restApiKey',
    };

    final Map<String, dynamic> basePayload = {
      'app_id': _appId,
      'target_channel': 'push',
      'headings': {'pt': titulo, 'en': titulo},
      'contents': {'pt': mensagem, 'en': mensagem},
      'small_icon': 'ic_launcher',
      'large_icon': 'ic_launcher',
      'chrome_web_icon': 'https://eletro-heinzen.vercel.app/icons/Icon-192.png',
      'chrome_web_badge': 'https://eletro-heinzen.vercel.app/icons/Icon-192.png',
      'android_accent_color': 'FF00D4FF',
      'priority': 10,
      'android_visibility': 1,
      if (comSom) 'android_sound': 'default',
      if (comSom) 'ios_sound': 'default',
      'ios_badgeType': 'Increase',
      'ios_badgeCount': 1,
      if (webUrl != null && webUrl.trim().isNotEmpty) 'url': webUrl.trim(),
      if (sendAfterUtc != null) 'send_after': sendAfterUtc,
      if (dados != null) 'data': dados,
    };

    String? extrairId(String body) {
      try {
        final dec = jsonDecode(body);
        if (dec is Map && dec['id'] != null && dec['id'].toString().trim().isNotEmpty) {
          return dec['id'].toString().trim();
        }
      } catch (_) {}
      return null;
    }

    try {
      final endpoint = _endpointNotificacoes();
      if (enviarParaTodos) {
        final payloadTodos = {
          ...basePayload,
          'included_segments': ['Total Subscriptions'],
        };
        final r = await http.post(endpoint, headers: headers, body: jsonEncode(payloadTodos)).timeout(const Duration(seconds: 10));
        return extrairId(r.body);
      }

      // 1. Dispara via Tags ("usuario" ou "nome") que nunca sofrem bloqueio de external_id no OneSignal v5
      final List<Map<String, dynamic>> filters = [];
      for (final d in destinos) {
        if (filters.isNotEmpty) filters.add({'operator': 'OR'});
        filters.add({'field': 'tag', 'key': 'usuario', 'relation': '=', 'value': d});
        filters.add({'operator': 'OR'});
        filters.add({'field': 'tag', 'key': 'nome', 'relation': '=', 'value': d});
      }
      final payloadTag = {
        ...basePayload,
        'filters': filters,
      };
      final respTag = await http.post(endpoint, headers: headers, body: jsonEncode(payloadTag)).timeout(const Duration(seconds: 10));
      final idTag = extrairId(respTag.body);

      // 2. Se o filtro por tag nao encontrou inscricao ativa, dispara tambem por external_id como fallback
      if (idTag == null || respTag.body.contains('not subscribed')) {
        final payloadAlias = {
          ...basePayload,
          'include_aliases': {'external_id': destinos},
        };
        final respAlias = await http.post(endpoint, headers: headers, body: jsonEncode(payloadAlias)).timeout(const Duration(seconds: 10));
        return extrairId(respAlias.body);
      }
      return idTag;
    } catch (e) {
      debugPrint('❌ Erro OneSignal REST: $e');
      return null;
    }
  }

  static Future<String?> agendarNotificacaoOS({
    required List<String> logins,
    required String titulo,
    required String mensagem,
    required String numeroOS,
    String? osId,
    String? sendAfterUtc,
    bool comSom = true,
  }) async {
    return _dispararREST(
      logins: logins,
      titulo: titulo,
      mensagem: mensagem,
      sendAfterUtc: sendAfterUtc,
      comSom: comSom,
      webUrl: 'https://eletro-heinzen.vercel.app/?os=${Uri.encodeComponent(numeroOS)}',
      dados: {
        'tipo': 'os_agendada',
        'numero_os': numeroOS,
        if (osId != null) 'os_id': osId,
      },
    );
  }

  static Future<bool> cancelarNotificacaoAgendada(String notificationId) async {
    final idLimpo = notificationId.trim();
    if (idLimpo.isEmpty) return false;
    try {
      final uri = kIsWeb
          ? Uri.parse('${Uri.base.origin}/api/push?id=${Uri.encodeComponent(idLimpo)}')
          : Uri.parse('https://api.onesignal.com/notifications/${Uri.encodeComponent(idLimpo)}?app_id=$_appId');
      final headers = <String, String>{
        if (!kIsWeb) 'Authorization': 'Key $_restApiKey',
      };
      final resp = await http.delete(uri, headers: headers).timeout(const Duration(seconds: 8));
      return resp.statusCode >= 200 && resp.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

    static Future<void> enviarNotificacaoChat({
    required String destinatarioLogin,
    required String remetenteNome,
    required String texto,
  }) async {
    await _dispararREST(
      logins: [destinatarioLogin],
      titulo: '💬 $remetenteNome',
      mensagem: texto,
      dados: {'tipo': 'chat', 'remetente': remetenteNome},
    );
  }

  static Future<void> enviarNotificacaoOficina({
    required String tecnicoLogin,
    required String numeroOS,
    required String cliente,
  }) async {
    await _dispararREST(
      logins: [tecnicoLogin],
      titulo: '🛠️ Nova O.S. na Oficina ($numeroOS)',
      mensagem: 'Cliente: $cliente. Equipamento em bancada destinado a você!',
      dados: {'tipo': 'ordem_servico', 'os_id': numeroOS, 'categoria': 'Oficina'},
    );
  }

  static Future<void> enviarNotificacaoOS({
    required String tecnicoLogin,
    required String numeroOS,
    required String cliente,
    String categoria = 'Padrão',
  }) async {
    String emoji = '📋';
    final catLimpa = categoria.trim();
    final catLower = catLimpa.toLowerCase();
    if (catLower.contains('emerg')) {
      emoji = '🚨';
    } else if (catLower.contains('urg')) {
      emoji = '⚡';
    } else if (catLower.contains('plant')) {
      emoji = '🌙';
    }
    await _dispararREST(
      logins: [tecnicoLogin],
      titulo: '$emoji O.S. Recebida ($numeroOS) • ${catLimpa.toUpperCase()}',
      mensagem: 'Cliente: $cliente\nPrioridade: $catLimpa. Toque para abrir os detalhes.',
      dados: {'tipo': 'ordem_servico', 'os_id': numeroOS, 'categoria': catLimpa},
    );
  }

  static Future<void> enviarNotificacaoDevolutivaOS({
    required String numeroOS,
    required String cliente,
    required String tecnicoNome,
  }) async {
    try {
      final res = await supabase
          .from('usuarios')
          .select('usuario, cargo')
          .or('cargo.ilike.master,cargo.ilike.senior,usuario.ilike.admin');
      final List<String> gestores = [];
      for (var u in res) {
        final login = (u['usuario'] ?? '').toString().trim().toLowerCase().replaceAll('@', '');
        if (login.isNotEmpty) gestores.add(login);
      }
      if (gestores.isNotEmpty) {
        await _dispararREST(
          logins: gestores,
          titulo: '💰 O.S. Liberada para Faturamento ($numeroOS)',
          mensagem: '$tecnicoNome finalizou a O.S. de $cliente. Pronta para precificação e faturamento!',
          dados: {'tipo': 'devolutiva_os', 'os_id': numeroOS, 'status_tela': 'O.S. liberada para faturamento'},
        );
      }
    } catch (_) {}
  }

  static Future<void> enviarPush({
    required String destinatarioLogin,
    required String titulo,
    required String mensagem,
    Map<String, dynamic>? dados,
  }) async {
    await _dispararREST(
      logins: [destinatarioLogin],
      titulo: titulo,
      mensagem: mensagem,
      dados: dados,
    );
  }

  static Future<void> agendarAlarmeNotaPush({
    required String tituloNota,
    required String conteudoNota,
    required DateTime dataAlarmeLocal,
  }) async {
    try {
      final sessao = await CacheOffline.obterSessaoAtiva();
      if (sessao == null) return;
      final agora = DateTime.now();
      // Se o alarme for para mais de 10 segundos no futuro, agenda com send_after; se for imediato, dispara agora
      final String? utcStr = dataAlarmeLocal.isAfter(agora.add(const Duration(seconds: 10)))
          ? dataAlarmeLocal.toUtc().toIso8601String()
          : null;
      await _dispararREST(
        logins: [sessao.usuario, sessao.nome],
        titulo: '⏰ ALARME: $tituloNota',
        mensagem: conteudoNota.isNotEmpty ? conteudoNota : 'Horário programado atingido!',
        sendAfterUtc: utcStr,
        dados: {'tipo': 'alarme_nota', 'titulo': tituloNota},
      );
    } catch (_) {}
  }
}

typedef BannerOSPrime = BannerEletroHeinzen;

class BannerEletroHeinzen extends StatelessWidget {
  final String subtituloTela;
  final bool exibirBotaoVoltar;
  final Widget? acaoDireita;

  const BannerEletroHeinzen({
    super.key,
    required this.subtituloTela,
    this.exibirBotaoVoltar = false,
    this.acaoDireita,
  });

    @override
  Widget build(BuildContext context) {
    final double largura = MediaQuery.of(context).size.width;
    final bool ehDesktop = largura > 650;
    final double alturaBanner = ehDesktop ? 90.0 : (largura * 0.185).clamp(56.0, 88.0);

    return Container(
      width: double.infinity,
      color: const Color(0xFF071426),
      child: SafeArea(
        bottom: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: alturaBanner,
              width: double.infinity,
              color: const Color(0xFF071426),
              child: Image.asset(
                'assets/cabecalho.png',
                fit: ehDesktop ? BoxFit.contain : BoxFit.fitWidth,
                alignment: Alignment.center,
                errorBuilder: (context, error, stackTrace) => Image.asset(
                  'cabecalho.png',
                  fit: ehDesktop ? BoxFit.contain : BoxFit.fitWidth,
                  alignment: Alignment.center,
                  errorBuilder: (context, error, stackTrace) => Container(
                    height: alturaBanner,
                    color: const Color(0xFF071E3D),
                    alignment: Alignment.center,
                    child: const Text(
                      'O.S. PRIME',
                      style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold, letterSpacing: 1.5),
                    ),
                  ),
                ),
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: const BoxDecoration(
                color: Color(0xFF071426),
                border: Border(bottom: BorderSide(color: Color(0x3300D4FF), width: 1.0)),
              ),
              child: Row(
                children: [
                  if (exibirBotaoVoltar) ...[
                    InkWell(
                      onTap: () => Navigator.maybePop(context),
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F354A),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: corCianoEletrico.withOpacity(0.6)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.arrow_back_ios_new, color: corCianoEletrico, size: 12),
                            SizedBox(width: 4),
                            Text('Voltar', style: TextStyle(color: corCianoEletrico, fontSize: 11, fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],

                  if (subtituloTela.trim().isNotEmpty)
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0x1F00D4FF),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: corCianoEletrico.withOpacity(0.55), width: 1.2),
                        ),
                        child: Text(
                          subtituloTela.toUpperCase(),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: corCianoSuave,
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 1.0,
                          ),
                        ),
                      ),
                    )
                  else
                    const Spacer(),

                  if (acaoDireita != null) ...[
                    const SizedBox(width: 8),
                    acaoDireita!,
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class FundoComArteApp extends StatelessWidget {
  final Widget child;
  const FundoComArteApp({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: double.infinity,
      color: corFundoApp,
      child: child,
    );
  }
}

// ============================================================================
// ÍCONE OFICIAL DO WHATSAPP (BALÃO VERDE + TELEFONE BRANCO INCLINADO)
// ============================================================================
class IconeWhatsAppOficial extends StatelessWidget {
  final double size;
  const IconeWhatsAppOficial({super.key, this.size = 24});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size(size, size),
            painter: _WhatsAppLogoPainter(),
          ),
          Transform.rotate(
            angle: -0.18,
            child: Icon(
              Icons.phone,
              color: Colors.white,
              size: size * 0.52,
            ),
          ),
        ],
      ),
    );
  }
}

class _WhatsAppLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF25D366)
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final w = size.width;
    final h = size.height;
    final r = w / 2;

    final pathCircle = Path()
      ..addOval(Rect.fromCircle(center: Offset(r, r), radius: r * 0.92));

    final pathTail = Path()
      ..moveTo(w * 0.24, h * 0.74)
      ..lineTo(w * 0.04, h * 0.95)
      ..lineTo(w * 0.38, h * 0.88)
      ..close();

    final combined = Path.combine(PathOperation.union, pathCircle, pathTail);
    canvas.drawPath(combined, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ============================================================================
// MOTOR DE GERAÇÃO E COMPARTILHAMENTO DE PDF (VERSÃO OFICIAL: ELETRO HEINZEN)
// ============================================================================
class PdfEngine {
  static const PdfColor _corAzulEscuroHeader = PdfColor.fromInt(0xFF030E21);
  static const PdfColor _corAzulMarinho = PdfColor.fromInt(0xFF071E3D);
  static const PdfColor _corCiano = PdfColor.fromInt(0xFF00A8CC);
  static const PdfColor _corCianoValor = PdfColor.fromInt(0xFF00D4FF);
  static const PdfColor _corPrataClaro = PdfColor.fromInt(0xFFDCE7F5);
  static const PdfColor _corLaranja = PdfColor.fromInt(0xFFE67E22);
  static const PdfColor _corTextoCinza = PdfColor.fromInt(0xFF4A5568);
  static const PdfColor _corFundoCinza = PdfColor.fromInt(0xFFF7FAFC);
  static const PdfColor _corBorda = PdfColor.fromInt(0xFFCBD5E1);

  static pw.MemoryImage? _cacheBannerCabecalho;

  static Future<pw.MemoryImage?> _carregarBannerCabecalho() async {
    if (_cacheBannerCabecalho != null) return _cacheBannerCabecalho;
    for (final caminho in ['assets/cabecalho.png', 'cabecalho.png']) {
      try {
        final data = await rootBundle.load(caminho);
        final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
        if (bytes.isNotEmpty) {
          _cacheBannerCabecalho = pw.MemoryImage(bytes);
          return _cacheBannerCabecalho;
        }
      } catch (_) {}
    }
    return null;
  }

  /// Higieniza caracteres especiais que a fonte Helvetica padrao do PDF nao desenha
  static String _limparTextoPdf(String texto) {
    return texto
        .replaceAll('•', '|')
        .replaceAll('–', '-')
        .replaceAll('—', '-')
        .replaceAll(RegExp(r'(OS-\d+)(Data de Emiss)', caseSensitive: false), r'$1  |  $2')
        .trim();
  }

  static String _gerarCodigoAutenticidade(String prefixo) {
    final ano = DateTime.now().year;
    final hash = DateTime.now().millisecondsSinceEpoch.toRadixString(16).toUpperCase();
    return '$prefixo-$ano-$hash';
  }

  static pw.Widget _construirCabecalhoEmpresa([pw.MemoryImage? imgBanner]) {
    final double larguraUtil = PdfPageFormat.a4.width - 48;
    double alturaProporcional = 74.0;
    if (imgBanner != null && (imgBanner.width ?? 0) > 0 && (imgBanner.height ?? 0) > 0) {
      alturaProporcional = larguraUtil * (imgBanner.height! / imgBanner.width!);
    }

    return pw.Container(
      width: double.infinity,
      decoration: pw.BoxDecoration(
        color: _corAzulEscuroHeader,
        borderRadius: pw.BorderRadius.circular(5),
        border: pw.Border.all(color: _corAzulMarinho, width: 0.8),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        mainAxisSize: pw.MainAxisSize.min,
        children: [
          if (imgBanner != null)
            pw.ClipRRect(
              horizontalRadius: 4,
              verticalRadius: 4,
              child: pw.SizedBox(
                width: larguraUtil,
                height: alturaProporcional,
                child: pw.Image(
                  imgBanner,
                  width: larguraUtil,
                  height: alturaProporcional,
                  fit: pw.BoxFit.fill,
                ),
              ),
            )
          else
            pw.Padding(
              padding: const pw.EdgeInsets.fromLTRB(10, 6, 10, 2),
              child: pw.Text(
                'ELETRO HEINZEN',
                style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
              ),
            ),
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.fromLTRB(10, 3, 10, 5),
            decoration: const pw.BoxDecoration(
              color: _corAzulEscuroHeader,
              border: pw.Border(top: pw.BorderSide(color: _corCiano, width: 0.6)),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'Comandos Eletricos  |  Motobombas  |  Saunas  |  Aquecedores  |  SPA',
                  style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: _corCianoValor),
                ),
                pw.SizedBox(height: 1.5),
                pw.Text(
                  'CNPJ: 25.454.483/0001-25  |  Rua Sao Pedro, 234 - Pereque, Porto Belo - SC',
                  style: const pw.TextStyle(fontSize: 7.5, color: _corPrataClaro),
                ),
                pw.SizedBox(height: 1),
                pw.Text(
                  'Fone: (47) 99649-2194  |  Cel/WhatsApp: (47) 98455-3301 (Plantao)',
                  style: const pw.TextStyle(fontSize: 7.5, color: _corPrataClaro),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _construirAssinaturas({
    required String nomeEmpresaResponsavel,
    required String cargoEmpresa,
    required String nomeCliente,
    required String cargoCliente,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(left: 10, right: 10, top: 18, bottom: 6),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Expanded(
            child: pw.Column(
              children: [
                pw.Container(height: 1, width: 180, color: PdfColors.black),
                pw.SizedBox(height: 4),
                pw.Text(
                  _limparTextoPdf(nomeEmpresaResponsavel).toUpperCase(),
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9.5),
                  textAlign: pw.TextAlign.center,
                ),
                pw.Text(
                  _limparTextoPdf(cargoEmpresa),
                  style: const pw.TextStyle(fontSize: 8, color: _corTextoCinza),
                  textAlign: pw.TextAlign.center,
                ),
              ],
            ),
          ),
          pw.SizedBox(width: 30),
          pw.Expanded(
            child: pw.Column(
              children: [
                pw.Container(height: 1, width: 180, color: PdfColors.black),
                pw.SizedBox(height: 4),
                pw.Text(
                  _limparTextoPdf(nomeCliente).toUpperCase(),
                  maxLines: 1,
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9.5),
                  textAlign: pw.TextAlign.center,
                ),
                pw.Text(
                  _limparTextoPdf(cargoCliente),
                  style: const pw.TextStyle(fontSize: 8, color: _corTextoCinza),
                  textAlign: pw.TextAlign.center,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static List<pw.Widget> _montarCardsFotosPadronizadas(List<FotoRelatorio>? fotos) {
    if (fotos == null || fotos.isEmpty) return [];
    final List<pw.Widget> cards = [];
    for (var f in fotos) {
      try {
        final arq = File(f.caminhoArquivo);
        if (arq.existsSync()) {
          final bytes = arq.readAsBytesSync();
          final imagemPdf = pw.MemoryImage(bytes is Uint8List ? bytes : Uint8List.fromList(bytes));
          cards.add(
            pw.Container(
              width: 168,
              padding: const pw.EdgeInsets.all(5),
              decoration: pw.BoxDecoration(
                color: PdfColors.white,
                border: pw.Border.all(color: _corBorda, width: 0.8),
                borderRadius: pw.BorderRadius.circular(5),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                mainAxisSize: pw.MainAxisSize.min,
                children: [
                  pw.Container(
                    width: 113,
                    height: 113,
                    decoration: pw.BoxDecoration(
                      color: _corFundoCinza,
                      borderRadius: pw.BorderRadius.circular(4),
                    ),
                    child: pw.ClipRRect(
                      horizontalRadius: 4,
                      verticalRadius: 4,
                      child: pw.Center(
                        child: pw.Image(imagemPdf, fit: pw.BoxFit.contain),
                      ),
                    ),
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    _limparTextoPdf(f.legenda.isNotEmpty ? f.legenda : 'Registro de Campo'),
                    textAlign: pw.TextAlign.center,
                    maxLines: 4,
                    style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold, color: PdfColors.black),
                  ),
                  if (f.avaria.trim().isNotEmpty)
                    pw.Text(
                      _limparTextoPdf(f.avaria),
                      textAlign: pw.TextAlign.center,
                      maxLines: 4,
                      style: const pw.TextStyle(fontSize: 7, color: _corLaranja),
                    ),
                ],
              ),
            ),
          );
        }
      } catch (_) {}
    }
    return cards;
  }

  static Future<Uint8List> gerarBytesPdf({
    dynamic cliente,
    dynamic servico,
    List<ItemServico>? itens,
    String? tipoDoc,
    String? destaque,
    String? obs,
    String? laudoDescritivo,
    List<EquipamentoRelatorio>? equipamentos,
    List<FotoRelatorio>? fotos,
    String? observacoes,
    double? valorTotal,
    String? tecnico,
  }) async {
    final file = await apenasGerarPdf(
      cliente: cliente,
      servico: servico,
      itens: itens,
      tipoDoc: tipoDoc,
      destaque: destaque,
      obs: obs,
      laudoDescritivo: laudoDescritivo,
      equipamentos: equipamentos,
      fotos: fotos,
      observacoes: observacoes,
      valorTotal: valorTotal,
      tecnico: tecnico,
    );
    return await file.readAsBytes();
  }
  static Future<File> apenasGerarPdf({
    dynamic cliente,
    dynamic servico,
    List<ItemServico>? itens,
    String? tipoDoc,
    String? destaque,
    String? obs,
    String? laudoDescritivo,
    List<EquipamentoRelatorio>? equipamentos,
    List<FotoRelatorio>? fotos,
    String? observacoes,
    double? valorTotal,
    String? tecnico,
    String? nomeArquivo,
    dynamic dados,
  }) async {
    final pdf = pw.Document();
    final imgBanner = await _carregarBannerCabecalho();
    final tipoDocumento = _limparTextoPdf((tipoDoc ?? 'ORÇAMENTO').toUpperCase());
    final codigoAutenticidade = _gerarCodigoAutenticidade('EH');
    final dataEmissaoFormatada = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());

    String nomeCli = '';
    String foneCli = '';
    String enderecoCli = '';
    String docCli = '';

    if (cliente is DadosCliente) {
      nomeCli = cliente.nome;
      foneCli = cliente.telefone;
      enderecoCli = cliente.enderecoCompleto;
      docCli = cliente.documento;
    } else if (cliente is Map) {
      nomeCli = (cliente['nome'] ?? '').toString();
      foneCli = (cliente['telefone'] ?? '').toString();
      enderecoCli = (cliente['endereco'] ?? '').toString();
      docCli = (cliente['documento'] ?? cliente['cpf_cnpj'] ?? cliente['cnpj'] ?? '').toString();
    }

    double totalCalculado = valorTotal ?? 0.0;
    if (totalCalculado == 0 && itens != null && itens.isNotEmpty) {
      totalCalculado = itens.fold(0.0, (acc, item) => acc + item.subtotal);
    }

    final fotosCards = _montarCardsFotosPadronizadas(fotos);
    final textoObsLimpo = _limparTextoPdf((obs ?? observacoes ?? '').toString());

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 24, vertical: 18),
        header: (pw.Context context) {
          if (context.pageNumber > 1) {
            return pw.SizedBox(height: 0, width: 0);
          }
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              _construirCabecalhoEmpresa(imgBanner),
              pw.SizedBox(height: 6),
            ],
          );
        },
        footer: (pw.Context context) => pw.Container(
          margin: const pw.EdgeInsets.only(top: 6),
          padding: const pw.EdgeInsets.only(top: 4),
          decoration: const pw.BoxDecoration(
            border: pw.Border(top: pw.BorderSide(color: _corBorda, width: 0.5)),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'Assinado digitalmente por Eletro Heinzen  |  Autenticidade: $codigoAutenticidade',
                style: const pw.TextStyle(fontSize: 7, color: _corTextoCinza),
              ),
              pw.Text(
                'Pagina ${context.pageNumber} de ${context.pagesCount}',
                style: const pw.TextStyle(fontSize: 7, color: _corTextoCinza),
              ),
            ],
          ),
        ),
        build: (pw.Context context) => [
          if (destaque != null && destaque.trim().isNotEmpty) ...[
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.symmetric(vertical: 4.5, horizontal: 8),
              decoration: pw.BoxDecoration(
                color: _corAzulMarinho,
                borderRadius: pw.BorderRadius.circular(3),
              ),
              child: pw.Text(
                _limparTextoPdf(destaque).toUpperCase(),
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(
                  color: PdfColors.white,
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 9.5,
                  letterSpacing: 0.8,
                ),
              ),
            ),
            pw.SizedBox(height: 6),
          ],
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: _corLaranja, width: 1.5),
                  borderRadius: pw.BorderRadius.circular(16),
                ),
                child: pw.Text(
                  tipoDocumento,
                  style: pw.TextStyle(color: _corLaranja, fontWeight: pw.FontWeight.bold, fontSize: 11.5),
                ),
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.RichText(
                    text: pw.TextSpan(
                      children: [
                        pw.TextSpan(text: 'EMISSAO: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8)),
                        pw.TextSpan(text: dataEmissaoFormatada, style: const pw.TextStyle(fontSize: 8)),
                      ],
                    ),
                  ),
                  pw.SizedBox(height: 1),
                  pw.RichText(
                    text: pw.TextSpan(
                      children: [
                        pw.TextSpan(text: 'AUTENTICIDADE: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8)),
                        pw.TextSpan(text: codigoAutenticidade, style: const pw.TextStyle(fontSize: 8)),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          pw.SizedBox(height: 8),
          pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              color: _corFundoCinza,
              border: pw.Border.all(color: _corBorda),
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: pw.Column(
              children: [
                pw.Row(
                  children: [
                    pw.Expanded(
                      flex: 6,
                      child: pw.RichText(
                        text: pw.TextSpan(
                          children: [
                            pw.TextSpan(text: 'Cliente: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8.5)),
                            pw.TextSpan(text: _limparTextoPdf(nomeCli).toUpperCase(), style: const pw.TextStyle(fontSize: 8.5)),
                          ],
                        ),
                      ),
                    ),
                    pw.Expanded(
                      flex: 4,
                      child: pw.RichText(
                        text: pw.TextSpan(
                          children: [
                            pw.TextSpan(text: 'Doc: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8.5)),
                            pw.TextSpan(text: _limparTextoPdf(docCli), style: const pw.TextStyle(fontSize: 8.5)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                pw.SizedBox(height: 4),
                pw.Row(
                  children: [
                    pw.Expanded(
                      flex: 6,
                      child: pw.RichText(
                        text: pw.TextSpan(
                          children: [
                            pw.TextSpan(text: 'End: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8.5)),
                            pw.TextSpan(text: _limparTextoPdf(enderecoCli), style: const pw.TextStyle(fontSize: 8.5)),
                          ],
                        ),
                      ),
                    ),
                    pw.Expanded(
                      flex: 4,
                      child: pw.RichText(
                        text: pw.TextSpan(
                          children: [
                            pw.TextSpan(text: 'Fone: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8.5)),
                            pw.TextSpan(text: _limparTextoPdf(foneCli), style: const pw.TextStyle(fontSize: 8.5)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 8),
          if (equipamentos != null && equipamentos.isNotEmpty) ...[
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(6),
              decoration: pw.BoxDecoration(
                color: _corFundoCinza,
                borderRadius: pw.BorderRadius.circular(4),
                border: pw.Border.all(color: _corBorda, width: 0.6),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('EQUIPAMENTOS AVALIADOS:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8, color: _corAzulMarinho)),
                  pw.SizedBox(height: 2),
                  ...equipamentos.map((eq) => pw.Text(
                        _limparTextoPdf('- ${eq.tipo}  |  Marca: ${eq.marca}  |  Modelo: ${eq.modelo}  |  Potencia: ${eq.potencia}  |  Tensao: ${eq.tensao}'),
                        style: const pw.TextStyle(fontSize: 7.5),
                      )),
                ],
              ),
            ),
            pw.SizedBox(height: 6),
          ],
          if (laudoDescritivo != null && laudoDescritivo.trim().isNotEmpty) ...[
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(6),
              decoration: pw.BoxDecoration(
                color: PdfColors.grey100,
                borderRadius: pw.BorderRadius.circular(4),
                border: pw.Border.all(color: _corBorda, width: 0.5),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('PARECER TECNICO / DIAGNOSTICO:', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8, color: _corAzulMarinho)),
                  pw.SizedBox(height: 2),
                  pw.Text(_limparTextoPdf(laudoDescritivo), style: const pw.TextStyle(fontSize: 7.8)),
                ],
              ),
            ),
            pw.SizedBox(height: 6),
          ],
          if (itens != null && itens.isNotEmpty) ...(() {
            final bool temVinculoEquip = itens.any((it) => it.equipamentoId.trim().isNotEmpty || it.equipamentoNome.trim().isNotEmpty);

            pw.Widget montarTabelaGrupo(List<ItemServico> listaItens, {String? tituloGrupo, String? subtituloGrupo, bool mostrarSubtotalGrupo = false}) {
              final double subGrupo = listaItens.fold(0.0, (acc, i) => acc + i.subtotal);
              return pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  if (tituloGrupo != null && tituloGrupo.trim().isNotEmpty)
                    pw.Container(
                      width: double.infinity,
                      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                      decoration: pw.BoxDecoration(
                        color: PdfColors.blueGrey50,
                        border: pw.Border.all(color: _corAzulMarinho, width: 0.6),
                      ),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            _limparTextoPdf(tituloGrupo),
                            style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8.2, color: _corAzulMarinho),
                          ),
                          if (subtituloGrupo != null && subtituloGrupo.trim().isNotEmpty)
                            pw.Text(
                              _limparTextoPdf(subtituloGrupo),
                              style: const pw.TextStyle(fontSize: 7.2, color: _corTextoCinza),
                            ),
                        ],
                      ),
                    ),
                  pw.Table(
                    columnWidths: const {
                      0: pw.FlexColumnWidth(5.5),
                      1: pw.FlexColumnWidth(1.2),
                      2: pw.FlexColumnWidth(2.0),
                      3: pw.FlexColumnWidth(2.0),
                    },
                    children: [
                      pw.TableRow(
                        decoration: const pw.BoxDecoration(color: _corAzulMarinho),
                        children: [
                          pw.Padding(
                            padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 6),
                            child: pw.Text('DESCRICAO', style: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 8)),
                          ),
                          pw.Padding(
                            padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 4),
                            child: pw.Text('QTD', textAlign: pw.TextAlign.center, style: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 8)),
                          ),
                          pw.Padding(
                            padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 4),
                            child: pw.Text('VALOR UNIT.', textAlign: pw.TextAlign.right, style: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 8)),
                          ),
                          pw.Padding(
                            padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 6),
                            child: pw.Text('SUBTOTAL', textAlign: pw.TextAlign.right, style: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 8)),
                          ),
                        ],
                      ),
                      ...listaItens.map((it) {
                        final qtdFmt = (it.quantidade % 1 == 0) ? it.quantidade.toInt().toString() : it.quantidade.toString();
                        return pw.TableRow(
                          decoration: const pw.BoxDecoration(
                            border: pw.Border(bottom: pw.BorderSide(color: _corBorda, width: 0.5)),
                          ),
                          children: [
                            pw.Padding(
                              padding: const pw.EdgeInsets.symmetric(vertical: 5.5, horizontal: 6),
                              child: pw.Text(_limparTextoPdf(it.descricao), style: const pw.TextStyle(fontSize: 8)),
                            ),
                            pw.Padding(
                              padding: const pw.EdgeInsets.symmetric(vertical: 5.5, horizontal: 4),
                              child: pw.Text(qtdFmt, textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 8)),
                            ),
                            pw.Padding(
                              padding: const pw.EdgeInsets.symmetric(vertical: 5.5, horizontal: 4),
                              child: pw.Text(
                                it.valorUnitario > 0 ? NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$').format(it.valorUnitario) : '-',
                                textAlign: pw.TextAlign.right,
                                style: const pw.TextStyle(fontSize: 8),
                              ),
                            ),
                            pw.Padding(
                              padding: const pw.EdgeInsets.symmetric(vertical: 5.5, horizontal: 6),
                              child: pw.Text(
                                it.subtotal > 0 ? NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$').format(it.subtotal) : '-',
                                textAlign: pw.TextAlign.right,
                                style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
                              ),
                            ),
                          ],
                        );
                      }),
                    ],
                  ),
                  if (mostrarSubtotalGrupo && subGrupo > 0)
                    pw.Container(
                      width: double.infinity,
                      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3.5),
                      decoration: const pw.BoxDecoration(
                        color: _corFundoCinza,
                        border: pw.Border(bottom: pw.BorderSide(color: _corBorda, width: 0.8)),
                      ),
                      child: pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                        children: [
                          pw.Text('Subtotal deste equipamento:', style: pw.TextStyle(fontSize: 7.8, fontWeight: pw.FontWeight.bold, color: _corAzulMarinho)),
                          pw.Text(
                            NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$').format(subGrupo),
                            style: pw.TextStyle(fontSize: 8.2, fontWeight: pw.FontWeight.bold, color: _corAzulMarinho),
                          ),
                        ],
                      ),
                    ),
                  pw.SizedBox(height: 6),
                ],
              );
            }

            if (!temVinculoEquip) {
              return <pw.Widget>[montarTabelaGrupo(itens)];
            }

            final List<pw.Widget> blocos = [];
            final Set<int> usados = {};
            int idxEq = 0;

            if (equipamentos != null && equipamentos.isNotEmpty) {
              for (final eq in equipamentos) {
                idxEq++;
                final List<ItemServico> itensEq = [];
                for (int i = 0; i < itens.length; i++) {
                  if (usados.contains(i)) continue;
                  final it = itens[i];
                  final matchId = it.equipamentoId.trim().isNotEmpty && it.equipamentoId.trim() == eq.id.trim();
                  final matchNome = it.equipamentoId.trim().isEmpty &&
                      it.equipamentoNome.trim().isNotEmpty &&
                      it.equipamentoNome.trim().toLowerCase() == eq.tituloResumo.trim().toLowerCase();
                  if (matchId || matchNome) {
                    itensEq.add(it);
                    usados.add(i);
                  }
                }
                if (itensEq.isNotEmpty) {
                  blocos.add(
                    montarTabelaGrupo(
                      itensEq,
                      tituloGrupo: 'EQUIPAMENTO $idxEq: ${eq.tituloResumo.toUpperCase()}',
                      subtituloGrupo: eq.fichaTecnicaResumo,
                      mostrarSubtotalGrupo: true,
                    ),
                  );
                }
              }
            }

            // Agrupa eventuais itens vinculados por nome fora da lista principal
            final Map<String, List<ItemServico>> extrasPorNome = {};
            final List<ItemServico> gerais = [];
            for (int i = 0; i < itens.length; i++) {
              if (usados.contains(i)) continue;
              final it = itens[i];
              if (it.equipamentoNome.trim().isNotEmpty) {
                extrasPorNome.putIfAbsent(it.equipamentoNome.trim(), () => []).add(it);
              } else {
                gerais.add(it);
              }
            }
            extrasPorNome.forEach((nomeEq, listaEq) {
              idxEq++;
              blocos.add(
                montarTabelaGrupo(
                  listaEq,
                  tituloGrupo: 'EQUIPAMENTO $idxEq: ${nomeEq.toUpperCase()}',
                  mostrarSubtotalGrupo: true,
                ),
              );
            });
            if (gerais.isNotEmpty) {
              blocos.add(
                montarTabelaGrupo(
                  gerais,
                  tituloGrupo: 'SERVICOS / ITENS GERAIS',
                  mostrarSubtotalGrupo: blocos.isNotEmpty,
                ),
              );
            }
            return blocos;
          }()),
          // TOTAL GERAL LOGO ABAIXO DOS ITENS (SEM BURACO EM BRANCO!)
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: pw.BoxDecoration(
              color: _corAzulMarinho,
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'TOTAL GERAL:',
                  style: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 10.5),
                ),
                pw.Text(
                  NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$').format(totalCalculado),
                  style: pw.TextStyle(color: _corCianoValor, fontWeight: pw.FontWeight.bold, fontSize: 13.5),
                ),
              ],
            ),
          ),
          if (textoObsLimpo.isNotEmpty) ...[
            pw.SizedBox(height: 5),
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(6),
              decoration: pw.BoxDecoration(
                color: _corFundoCinza,
                borderRadius: pw.BorderRadius.circular(3),
                border: pw.Border.all(color: _corBorda, width: 0.5),
              ),
              child: pw.RichText(
                text: pw.TextSpan(
                  children: [
                    pw.TextSpan(text: 'Obs/Garantia: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 7.8, color: PdfColors.black)),
                    pw.TextSpan(text: textoObsLimpo, style: const pw.TextStyle(fontSize: 7.8, color: _corTextoCinza)),
                  ],
                ),
              ),
            ),
          ],
          // FOTOS PADRONIZADAS (4x4 CM) ACIMA DAS ASSINATURAS E NA MESMA FOLHA
          if (fotosCards.isNotEmpty) ...[
            pw.SizedBox(height: 10),
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: pw.BoxDecoration(
                color: _corFundoCinza,
                borderRadius: pw.BorderRadius.circular(4),
                border: pw.Border.all(color: _corBorda, width: 0.7),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'LAUDO FOTOGRAFICO DE CAMPO / BANCADA',
                    style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: _corAzulMarinho),
                  ),
                  pw.Text(
                    'Fotos Padronizadas (4x4 cm)',
                    style: const pw.TextStyle(fontSize: 7.2, color: _corTextoCinza),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 6),
            pw.Wrap(
              spacing: 8,
              runSpacing: 8,
              children: fotosCards,
            ),
          ],
          // ASSINATURAS SEMPRE POR ULTIMO (ABAIXO DAS FOTOS)
          _construirAssinaturas(
            nomeEmpresaResponsavel: 'ELETRO HEINZEN',
            cargoEmpresa: tecnico != null && tecnico.isNotEmpty ? tecnico : 'Stanley Heinzen',
            nomeCliente: nomeCli.isNotEmpty ? nomeCli : 'Assinatura do Cliente',
            cargoCliente: 'Assinatura do Cliente / Aceite',
          ),
        ],
      ),
    );

    final bytes = await pdf.save();
    final tipoSanitizado = tipoDocumento.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    final nomeBruto = (nomeArquivo != null && nomeArquivo.trim().isNotEmpty) ? nomeArquivo.trim() : '${tipoSanitizado}_${DateTime.now().millisecondsSinceEpoch}.pdf';
    final nomeDoc = nomeBruto.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    if (kIsWeb) {
      final file = File(nomeDoc);
      await file.writeAsBytes(bytes);
      return file;
    }
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$nomeDoc');
      await file.writeAsBytes(bytes);
      return file;
    } catch (_) {
      final file = File(nomeDoc);
      await file.writeAsBytes(bytes);
      return file;
    }
  }

  static Future<void> gerarECompartilhar({
    dynamic cliente,
    dynamic servico,
    List<ItemServico>? itens,
    String? tipoDoc,
    String? destaque,
    String? obs,
    String? laudoDescritivo,
    List<EquipamentoRelatorio>? equipamentos,
    List<FotoRelatorio>? fotos,
    String? observacoes,
    double? valorTotal,
    String? tecnico,
    dynamic dados,
    BuildContext? context,
  }) async {
    final file = await apenasGerarPdf(
      cliente: cliente,
      servico: servico,
      itens: itens,
      tipoDoc: tipoDoc,
      destaque: destaque,
      obs: obs,
      laudoDescritivo: laudoDescritivo,
      equipamentos: equipamentos,
      fotos: fotos,
      observacoes: observacoes,
      valorTotal: valorTotal,
      tecnico: tecnico,
      dados: dados,
    );
    try {
      final bPdf = await file.readAsBytes();
      final nomeArqPdf = file.path.split('/').last.split('\\\\').last;
      await ServicoArquivoUniversal.compartilharOuBaixarPdf(bPdf, nomeArqPdf.isNotEmpty ? nomeArqPdf : 'documento_eletro_heinzen.pdf', 'Documento Eletro Heinzen');
    } catch (_) {}
  }

  static Future<File> gerarPdfRelatorioCompleto(RelatorioCondominioModel r) async {
    final pdf = pw.Document();
    final imgBanner = await _carregarBannerCabecalho();
    final codigoLaudo = _gerarCodigoAutenticidade('EH-REL');
    final dataEmissaoTexto = r.dataEmissao.isNotEmpty
        ? _limparTextoPdf(r.dataEmissao)
        : DateFormat('dd/MM/yyyy - HH:mm').format(DateTime.now());

    final listaFotosRender = _montarCardsFotosPadronizadas(r.fotos);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 24, vertical: 18),
        header: (pw.Context context) {
          if (context.pageNumber > 1) {
            return pw.SizedBox(height: 0, width: 0);
          }
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              _construirCabecalhoEmpresa(imgBanner),
              pw.SizedBox(height: 6),
            ],
          );
        },
        footer: (pw.Context context) => pw.Padding(
          padding: const pw.EdgeInsets.only(top: 6),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'Laudo Tecnico Oficial Eletro Heinzen  |  Cod: $codigoLaudo',
                style: const pw.TextStyle(fontSize: 7, color: _corTextoCinza),
              ),
              pw.Text(
                'Pagina ${context.pageNumber} de ${context.pagesCount}',
                style: const pw.TextStyle(fontSize: 7, color: _corTextoCinza),
              ),
            ],
          ),
        ),
        build: (pw.Context context) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: _corCiano, width: 1.5),
                  borderRadius: pw.BorderRadius.circular(16),
                ),
                child: pw.Text(
                  _limparTextoPdf(r.tipoDocumento).toUpperCase(),
                  style: pw.TextStyle(color: _corCiano, fontWeight: pw.FontWeight.bold, fontSize: 11),
                ),
              ),
              pw.RichText(
                text: pw.TextSpan(
                  children: [
                    pw.TextSpan(text: 'EMISSAO: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8)),
                    pw.TextSpan(text: dataEmissaoTexto, style: const pw.TextStyle(fontSize: 8)),
                  ],
                ),
              ),
            ],
          ),
          pw.SizedBox(height: 8),
          pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              color: _corFundoCinza,
              border: pw.Border.all(color: _corBorda),
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: pw.Column(
              children: [
                pw.Row(
                  children: [
                    pw.Expanded(
                      child: pw.RichText(
                        text: pw.TextSpan(
                          children: [
                            pw.TextSpan(text: 'CONDOMINIO / LOCAL: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8.5)),
                            pw.TextSpan(text: _limparTextoPdf(r.nomeCondominio).toUpperCase(), style: const pw.TextStyle(fontSize: 8.5)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                pw.SizedBox(height: 3),
                pw.Row(
                  children: [
                    pw.Expanded(
                      flex: 6,
                      child: pw.RichText(
                        text: pw.TextSpan(
                          children: [
                            pw.TextSpan(text: 'RESPONSAVEL / SINDICO: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8.5)),
                            pw.TextSpan(text: _limparTextoPdf(r.sindicoResponsavel), style: const pw.TextStyle(fontSize: 8.5)),
                          ],
                        ),
                      ),
                    ),
                    pw.Expanded(
                      flex: 4,
                      child: pw.RichText(
                        text: pw.TextSpan(
                          children: [
                            pw.TextSpan(text: 'Fone: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8.5)),
                            pw.TextSpan(text: _limparTextoPdf(r.telefone), style: const pw.TextStyle(fontSize: 8.5)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                pw.SizedBox(height: 3),
                pw.Row(
                  children: [
                    pw.Expanded(
                      child: pw.RichText(
                        text: pw.TextSpan(
                          children: [
                            pw.TextSpan(text: 'End: ', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8.5)),
                            pw.TextSpan(text: _limparTextoPdf(r.enderecoCompleto), style: const pw.TextStyle(fontSize: 8.5)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 8),
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.symmetric(vertical: 4),
            decoration: pw.BoxDecoration(
              color: _corAzulMarinho,
              borderRadius: pw.BorderRadius.circular(3),
            ),
            child: pw.Text(
              r.tituloLaudo.isNotEmpty ? _limparTextoPdf(r.tituloLaudo).toUpperCase() : 'LAUDO TECNICO',
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 9.5),
            ),
          ),
          pw.SizedBox(height: 6),
          if (r.equipamentos.isNotEmpty) ...[
            pw.Text(
              'EQUIPAMENTOS AVALIADOS / OBJETO DO LAUDO:',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8, color: _corAzulMarinho),
            ),
            pw.SizedBox(height: 3),
            pw.Table(
              columnWidths: const {
                0: pw.FlexColumnWidth(2.5),
                1: pw.FlexColumnWidth(2.0),
                2: pw.FlexColumnWidth(2.0),
                3: pw.FlexColumnWidth(1.5),
                4: pw.FlexColumnWidth(1.5),
              },
              children: [
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: _corAzulMarinho),
                  children: [
                    pw.Padding(padding: const pw.EdgeInsets.all(4), child: pw.Text('TIPO', style: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 7.5))),
                    pw.Padding(padding: const pw.EdgeInsets.all(4), child: pw.Text('MARCA', style: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 7.5))),
                    pw.Padding(padding: const pw.EdgeInsets.all(4), child: pw.Text('MODELO', style: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 7.5))),
                    pw.Padding(padding: const pw.EdgeInsets.all(4), child: pw.Text('POTENCIA', style: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 7.5))),
                    pw.Padding(padding: const pw.EdgeInsets.all(4), child: pw.Text('TENSAO', style: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 7.5))),
                  ],
                ),
                ...r.equipamentos.map((eq) {
                  return pw.TableRow(
                    decoration: const pw.BoxDecoration(
                      border: pw.Border(bottom: pw.BorderSide(color: _corBorda, width: 0.5)),
                    ),
                    children: [
                      pw.Padding(padding: const pw.EdgeInsets.all(4), child: pw.Text(_limparTextoPdf(eq.tipo), style: const pw.TextStyle(fontSize: 7.5))),
                      pw.Padding(padding: const pw.EdgeInsets.all(4), child: pw.Text(_limparTextoPdf(eq.marca), style: const pw.TextStyle(fontSize: 7.5))),
                      pw.Padding(padding: const pw.EdgeInsets.all(4), child: pw.Text(_limparTextoPdf(eq.modelo), style: const pw.TextStyle(fontSize: 7.5))),
                      pw.Padding(padding: const pw.EdgeInsets.all(4), child: pw.Text(_limparTextoPdf(eq.potencia), style: const pw.TextStyle(fontSize: 7.5))),
                      pw.Padding(padding: const pw.EdgeInsets.all(4), child: pw.Text(_limparTextoPdf(eq.tensao), style: const pw.TextStyle(fontSize: 7.5))),
                    ],
                  );
                }),
              ],
            ),
            pw.SizedBox(height: 8),
          ],
          if (r.diagnosticoTecnico.isNotEmpty) ...[
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(6),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: _corCiano, width: 1.2),
                borderRadius: pw.BorderRadius.circular(4),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'DIAGNOSTICO TECNICO E CONSTATACOES:',
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8, color: _corAzulMarinho),
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    _limparTextoPdf(r.diagnosticoTecnico),
                    style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.black),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 8),
          ],
          if (r.recomendacoesServicos.isNotEmpty) ...[
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(6),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: _corLaranja, width: 1.2),
                borderRadius: pw.BorderRadius.circular(4),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'RECOMENDACOES E SERVICOS PROPOSTOS:',
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8, color: _corLaranja),
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    _limparTextoPdf(r.recomendacoesServicos),
                    style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.black),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 10),
          ],
          if (listaFotosRender.isNotEmpty) ...[
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(
                color: _corFundoCinza,
                borderRadius: pw.BorderRadius.circular(5),
                border: pw.Border.all(color: _corBorda, width: 0.7),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'LAUDO FOTOGRAFICO DE REGISTRO (4x4 CM)',
                    style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: _corAzulMarinho),
                  ),
                  pw.SizedBox(height: 6),
                  pw.Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: listaFotosRender,
                  ),
                ],
              ),
            ),
          ],
          _construirAssinaturas(
            nomeEmpresaResponsavel: 'ELETRO HEINZEN',
            cargoEmpresa: r.tecnico.isNotEmpty ? r.tecnico : 'Administrador Heinzen',
            nomeCliente: r.nomeCondominio.isNotEmpty ? r.nomeCondominio : 'Condominio',
            cargoCliente: 'Assinatura do Sindico / Condominio',
          ),
        ],
      ),
    );

    final bytes = await pdf.save();
    final nomeDoc = 'relatorio_${DateTime.now().millisecondsSinceEpoch}.pdf';
    if (kIsWeb) {
      final file = File(nomeDoc);
      await file.writeAsBytes(bytes);
      return file;
    }
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$nomeDoc');
      await file.writeAsBytes(bytes);
      return file;
    } catch (_) {
      final file = File(nomeDoc);
      await file.writeAsBytes(bytes);
      return file;
    }
  }

  static Future<File> gerarRelatorioFaturamentoPdf({
    required String tipoRelatorio,
    required List servicos,
    dynamic usuarioLogado,
    dynamic filtroData,
  }) async {
    final pdf = pw.Document();
    final imgBanner = await _carregarBannerCabecalho();
    final dataEmissaoTexto = DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now());

    double somaTotal = 0.0;
    for (var s in servicos) {
      final val = double.tryParse((s['valor'] ?? s['valor_total'] ?? s['valor_unitario'] ?? 0).toString()) ?? 0.0;
      somaTotal += val;
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 24, vertical: 18),
        header: (pw.Context context) {
          if (context.pageNumber > 1) {
            return pw.SizedBox(height: 0, width: 0);
          }
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              _construirCabecalhoEmpresa(imgBanner),
              pw.SizedBox(height: 6),
            ],
          );
        },
        build: (pw.Context context) => [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: _corCiano, width: 1.5),
                  borderRadius: pw.BorderRadius.circular(14),
                ),
                child: pw.Text(
                  'RELATORIO DE ${_limparTextoPdf(tipoRelatorio).toUpperCase()}',
                  style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: _corCiano),
                ),
              ),
              pw.Text('EMISSAO: $dataEmissaoTexto', style: const pw.TextStyle(fontSize: 8, color: _corTextoCinza)),
            ],
          ),
          pw.SizedBox(height: 10),
          pw.Table(
            columnWidths: const {
              0: pw.FlexColumnWidth(2.0),
              1: pw.FlexColumnWidth(3.5),
              2: pw.FlexColumnWidth(4.5),
              3: pw.FlexColumnWidth(2.0),
            },
            children: [
              pw.TableRow(
                decoration: const pw.BoxDecoration(color: _corAzulMarinho),
                children: [
                  pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text('DATA', style: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 8))),
                  pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text('CLIENTE', style: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 8))),
                  pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text('DESCRICAO', style: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 8))),
                  pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text('VALOR', textAlign: pw.TextAlign.right, style: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 8))),
                ],
              ),
              ...servicos.map((s) {
                final d = _limparTextoPdf((s['data'] ?? s['data_execucao'] ?? '').toString());
                final c = _limparTextoPdf((s['cliente'] ?? s['nome_cliente'] ?? '').toString());
                final desc = _limparTextoPdf((s['descricao'] ?? '').toString());
                final val = double.tryParse((s['valor'] ?? s['valor_total'] ?? s['valor_unitario'] ?? 0).toString()) ?? 0.0;
                return pw.TableRow(
                  decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _corBorda, width: 0.5))),
                  children: [
                    pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text(d, style: const pw.TextStyle(fontSize: 8))),
                    pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text(c, style: const pw.TextStyle(fontSize: 8))),
                    pw.Padding(padding: const pw.EdgeInsets.all(5), child: pw.Text(desc, style: const pw.TextStyle(fontSize: 8))),
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(5),
                      child: pw.Text(
                        NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$').format(val),
                        textAlign: pw.TextAlign.right,
                        style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
                      ),
                    ),
                  ],
                );
              }),
            ],
          ),
          pw.SizedBox(height: 12),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: pw.BoxDecoration(color: _corAzulMarinho, borderRadius: pw.BorderRadius.circular(4)),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('TOTAL DO PERIODO:', style: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 10)),
                pw.Text(
                  NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$').format(somaTotal),
                  style: pw.TextStyle(color: _corCianoValor, fontWeight: pw.FontWeight.bold, fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    final bytes = await pdf.save();
    final nomeDoc = 'faturamento_${DateTime.now().millisecondsSinceEpoch}.pdf';
    if (kIsWeb) {
      final file = File(nomeDoc);
      await file.writeAsBytes(bytes);
      return file;
    }
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$nomeDoc');
      await file.writeAsBytes(bytes);
      return file;
    } catch (_) {
      final file = File(nomeDoc);
      await file.writeAsBytes(bytes);
      return file;
    }
  }
}

