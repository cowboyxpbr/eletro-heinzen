import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'app_base.dart';

class ServicoLicencaBugs {
  static void inicializarCapturaDeErrosGlobal() {}
  static void abrirModalReportarBug(BuildContext context, UsuarioApp usuario) {}
  static void abrirModalCadastroEmpresaComChave(BuildContext context) {}
  static String identificarPlano(String? chave) => 'ILIMITADO';
  static int diasDoPlano(String plano) => 36500;

  static const String _chaveFilaOSOffline = 'fila_os_offline_v1';

  static Future<List<Map<String, dynamic>>> lerCacheTabelaLocal(String tabela) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('cache_off_tabela_$tabela');
      if (raw != null && raw.trim().isNotEmpty) {
        final List dec = jsonDecode(raw);
        return dec.map((e) => Map<String, dynamic>.from(e)).toList();
      }
    } catch (_) {}
    return [];
  }

  static Future<void> salvarCacheTabelaLocal(String tabela, List<Map<String, dynamic>> lista) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('cache_off_tabela_$tabela', jsonEncode(lista));
    } catch (_) {}
  }

  static Future<void> aplicarUpdateLocalEEnfileirarOS({
    dynamic id,
    String? numeroOS,
    required Map<String, dynamic> dados,
    bool ehInsert = false,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lista = await lerCacheTabelaLocal('ordens_servico');
      final idStr = (id ?? '').toString().trim();
      final numStr = (numeroOS ?? dados['numero_os'] ?? '').toString().trim().toLowerCase();
      bool achou = false;

      for (int i = 0; i < lista.length; i++) {
        final itemId = (lista[i]['id'] ?? '').toString().trim();
        final itemNum = (lista[i]['numero_os'] ?? '').toString().trim().toLowerCase();
        if ((idStr.isNotEmpty && itemId == idStr) || (numStr.isNotEmpty && itemNum == numStr)) {
          lista[i] = {...lista[i], ...dados};
          achou = true;
          break;
        }
      }
      if (!achou) {
        lista.insert(0, {
          'id': id ?? DateTime.now().millisecondsSinceEpoch,
          if (numeroOS != null) 'numero_os': numeroOS,
          ...dados,
        });
      }
      await salvarCacheTabelaLocal('ordens_servico', lista);

      final filaRaw = prefs.getString(_chaveFilaOSOffline);
      final List<Map<String, dynamic>> fila = (filaRaw != null && filaRaw.isNotEmpty)
          ? (jsonDecode(filaRaw) as List).map((e) => Map<String, dynamic>.from(e)).toList()
          : [];
      fila.add({
        'id': id,
        'numero_os': numeroOS ?? dados['numero_os'],
        'dados': dados,
        'eh_insert': ehInsert,
        'ts': DateTime.now().millisecondsSinceEpoch,
      });
      await prefs.setString(_chaveFilaOSOffline, jsonEncode(fila));
    } catch (_) {}
  }

  static Future<void> sincronizarFilaOSOffline() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final filaRaw = prefs.getString(_chaveFilaOSOffline);
      if (filaRaw == null || filaRaw.trim().isEmpty) return;

      final List<Map<String, dynamic>> fila =
          (jsonDecode(filaRaw) as List).map((e) => Map<String, dynamic>.from(e)).toList();
      if (fila.isEmpty) return;

      final List<Map<String, dynamic>> restantes = [];
      for (final item in fila) {
        try {
          final Map<String, dynamic> dados = Map<String, dynamic>.from(item['dados'] ?? {});
          final dynamic id = item['id'];
          final String numOS = (item['numero_os'] ?? '').toString().trim();
          final bool ehInsert = item['eh_insert'] == true;

          if (ehInsert) {
            if (numOS.isNotEmpty) {
              final ex = await supabase.from('ordens_servico').select('id').eq('numero_os', numOS).maybeSingle().timeout(const Duration(seconds: 5));
              if (ex != null && ex['id'] != null) {
                await supabase.from('ordens_servico').update(dados).eq('id', ex['id']).timeout(const Duration(seconds: 5));
              } else {
                await supabase.from('ordens_servico').insert(dados).timeout(const Duration(seconds: 5));
              }
            } else {
              await supabase.from('ordens_servico').insert(dados).timeout(const Duration(seconds: 5));
            }
          } else {
            bool sincronizouItem = false;
            if (id != null && id.toString().trim().isNotEmpty) {
              final idNum = int.tryParse(id.toString()) ?? id;
              final up = await supabase.from('ordens_servico').update(dados).eq('id', idNum).select('id').timeout(const Duration(seconds: 5));
              if (up.isNotEmpty) sincronizouItem = true;
            }
            if (!sincronizouItem && numOS.isNotEmpty) {
              await supabase.from('ordens_servico').update(dados).eq('numero_os', numOS).timeout(const Duration(seconds: 5));
            }
          }
        } catch (_) {
          restantes.add(item);
        }
      }
      await prefs.setString(_chaveFilaOSOffline, jsonEncode(restantes));
    } catch (_) {}
  }

  static const String _chaveFilaServicosUpdatesOffline = 'fila_servicos_updates_offline_v1';

  static Future<void> aplicarUpdateLocalEEnfileirarServico({
    dynamic id,
    String? numeroOS,
    required Map<String, dynamic> dados,
    bool ehInsert = false,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lista = await lerCacheTabelaLocal('servicos');
      final idStr = (id ?? '').toString().trim();
      final numStr = (numeroOS ?? '').toString().trim().toLowerCase();
      bool achou = false;

      for (int i = 0; i < lista.length; i++) {
        final itemId = (lista[i]['id'] ?? '').toString().trim();
        final itemDesc = (lista[i]['descricao'] ?? '').toString().toLowerCase();
        if ((idStr.isNotEmpty && !idStr.startsWith('os_') && itemId == idStr) ||
            (numStr.isNotEmpty && itemDesc.contains(numStr))) {
          lista[i] = {...lista[i], ...dados};
          achou = true;
          break;
        }
      }
      if (!achou) {
        lista.insert(0, {
          'id': (id != null && !id.toString().startsWith('os_')) ? id : DateTime.now().millisecondsSinceEpoch,
          ...dados,
        });
      }
      await salvarCacheTabelaLocal('servicos', lista);

      final filaRaw = prefs.getString(_chaveFilaServicosUpdatesOffline);
      final List<Map<String, dynamic>> fila = (filaRaw != null && filaRaw.isNotEmpty)
          ? (jsonDecode(filaRaw) as List).map((e) => Map<String, dynamic>.from(e)).toList()
          : [];
      fila.add({
        'id': id,
        'numero_os': numeroOS,
        'dados': dados,
        'eh_insert': ehInsert,
        'ts': DateTime.now().millisecondsSinceEpoch,
      });
      await prefs.setString(_chaveFilaServicosUpdatesOffline, jsonEncode(fila));
    } catch (_) {}
  }

  static Future<void> sincronizarFilaServicosUpdatesOffline() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final filaRaw = prefs.getString(_chaveFilaServicosUpdatesOffline);
      if (filaRaw == null || filaRaw.trim().isEmpty) return;
      final List<Map<String, dynamic>> fila =
          (jsonDecode(filaRaw) as List).map((e) => Map<String, dynamic>.from(e)).toList();
      if (fila.isEmpty) return;

      final List<Map<String, dynamic>> restantes = [];
      for (final item in fila) {
        try {
          final Map<String, dynamic> dados = Map<String, dynamic>.from(item['dados'] ?? {});
          final dynamic id = item['id'];
          final String numOS = (item['numero_os'] ?? '').toString().trim();
          final bool ehInsert = item['eh_insert'] == true;

          if (ehInsert || id == null || id.toString().startsWith('os_')) {
            if (numOS.isNotEmpty) {
              final busca = await supabase.from('servicos').select('id').ilike('descricao', '%$numOS%').limit(1).timeout(const Duration(seconds: 5));
              if (busca.isNotEmpty) {
                await supabase.from('servicos').update(dados).eq('id', busca.first['id']).timeout(const Duration(seconds: 5));
              } else {
                await supabase.from('servicos').insert(dados).timeout(const Duration(seconds: 5));
              }
            } else {
              await supabase.from('servicos').insert(dados).timeout(const Duration(seconds: 5));
            }
          } else {
            final idNum = int.tryParse(id.toString()) ?? id;
            await supabase.from('servicos').update(dados).eq('id', idNum).timeout(const Duration(seconds: 5));
          }
        } catch (_) {
          restantes.add(item);
        }
      }
      await prefs.setString(_chaveFilaServicosUpdatesOffline, jsonEncode(restantes));
    } catch (_) {}
  }

  static Stream<List<Map<String, dynamic>>> streamTabelaSegura(
    String tabela, {
    String? orderBy,
    bool ascending = true,
    int? limit,
  }) async* {
    String ultimoJson = '';

    final cacheInicial = await lerCacheTabelaLocal(tabela);
    if (cacheInicial.isNotEmpty) {
      ultimoJson = jsonEncode(cacheInicial);
      yield cacheInicial;
    }

    while (true) {
      try {
        if (tabela == 'ordens_servico') {
          await sincronizarFilaOSOffline();
        } else if (tabela == 'servicos') {
          await sincronizarFilaServicosUpdatesOffline();
        }
        dynamic query = supabase.from(tabela).select();
        if (orderBy != null) query = query.order(orderBy, ascending: ascending);
        if (limit != null) query = query.limit(limit);
        final res = await query.timeout(const Duration(seconds: 6));
        final lista = List<Map<String, dynamic>>.from(res as List);
        await salvarCacheTabelaLocal(tabela, lista);
        final novoJson = jsonEncode(lista);
        if (novoJson != ultimoJson) {
          ultimoJson = novoJson;
          yield lista;
        }
      } catch (_) {
        final cacheAtual = await lerCacheTabelaLocal(tabela);
        final jsonCache = jsonEncode(cacheAtual);
        if (jsonCache != ultimoJson) {
          ultimoJson = jsonCache;
          yield cacheAtual;
        }
      }
      await Future.delayed(const Duration(seconds: 3));
    }
  }
}

class MonitorLicencaMasterWidget extends StatelessWidget {
  final UsuarioApp usuarioLogado;
  const MonitorLicencaMasterWidget({super.key, required this.usuarioLogado});
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
