// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'dart:js' as js;
import 'package:flutter/foundation.dart';

class ServicoPushApp {
  static final ValueNotifier<String?> osPendenteAbertura = ValueNotifier<String?>(null);

  static Future<void> inicializar() async {
    try {
      final osParam = Uri.base.queryParameters['os'];
      if (osParam != null && osParam.trim().isNotEmpty) {
        osPendenteAbertura.value = osParam.trim();
      }
    } catch (_) {}
  }

  static Future<void> login(String user, String nome, String cargo) async {
    try {
      final ep = js.context['eletroPush'];
      if (ep != null) {
        ep.callMethod('login', [user, nome, cargo]);
      }
    } catch (_) {}
  }

  static Future<bool> pedirPermissao() async {
    try {
      final ep = js.context['eletroPush'];
      if (ep != null) {
        ep.callMethod('pedirPermissao', []);
      }
      await Future.delayed(const Duration(milliseconds: 500));
      return temPermissao();
    } catch (_) {
      return false;
    }
  }

  static bool temPermissao() {
    try {
      final ep = js.context['eletroPush'];
      if (ep != null) {
        return ep.callMethod('temPermissao', []) == true;
      }
    } catch (_) {}
    return false;
  }

  static void exibirNotificacaoLocalWeb(String titulo, String corpo, {String? numeroOS}) {
    try {
      final ep = js.context['eletroPush'];
      if (ep != null) {
        final url = (numeroOS != null && numeroOS.isNotEmpty)
            ? '${Uri.base.origin}/?os=${Uri.encodeComponent(numeroOS)}'
            : Uri.base.origin;
        ep.callMethod('exibirNotificacaoLocal', [titulo, corpo, url]);
      }
    } catch (_) {}
  }

  static void tocarSomAlerta() {
    try {
      final ep = js.context['eletroPush'];
      if (ep != null) {
        ep.callMethod('tocarSomAlerta', []);
      }
    } catch (_) {}
  }

  static Future<void> salvarPreferenciaLocal(String chave, String valor) async {
    try {
      html.window.localStorage['eh_pref_$chave'] = valor;
    } catch (_) {}
  }

  static Future<String?> lerPreferenciaLocal(String chave) async {
    try {
      return html.window.localStorage['eh_pref_$chave'];
    } catch (_) {
      return null;
    }
  }
}