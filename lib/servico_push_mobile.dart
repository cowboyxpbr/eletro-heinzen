import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';
import 'package:path_provider/path_provider.dart';

class ServicoPushApp {
  static final ValueNotifier<String?> osPendenteAbertura = ValueNotifier<String?>(null);

  static Future<void> inicializar() async {
    try {
      OneSignal.initialize("5174ec50-0787-4708-ae16-f2674e42c657");
      await OneSignal.Notifications.requestPermission(true);
      OneSignal.Notifications.addForegroundWillDisplayListener((event) {
        event.notification.display();
      });
      OneSignal.Notifications.addClickListener((event) {
        try {
          final data = event.notification.additionalData;
          if (data != null) {
            final numOs = (data['numero_os'] ?? data['os_id'] ?? '').toString().trim();
            if (numOs.isNotEmpty) {
              osPendenteAbertura.value = numOs;
            }
          }
        } catch (_) {}
      });
    } catch (_) {}
  }

  static Future<void> login(String user, String nome, String cargo) async {
    try {
      await OneSignal.login(user);
      OneSignal.User.addTagWithKey("usuario", user);
      OneSignal.User.addTagWithKey("nome", nome);
      OneSignal.User.addTagWithKey("cargo", cargo);
    } catch (_) {}
  }

  static Future<bool> pedirPermissao() async {
    try {
      return await OneSignal.Notifications.requestPermission(true);
    } catch (_) {
      return false;
    }
  }

  static bool temPermissao() {
    try {
      return OneSignal.Notifications.permission;
    } catch (_) {
      return true;
    }
  }

  static void exibirNotificacaoLocalWeb(String titulo, String corpo, {String? numeroOS}) {}

  static void tocarSomAlerta() {
    try {
      HapticFeedback.heavyImpact();
      SystemSound.play(SystemSoundType.alert);
    } catch (_) {}
  }

  static Future<void> salvarPreferenciaLocal(String chave, String valor) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final f = File('${dir.path}/pref_$chave.json');
      await f.writeAsString(valor);
    } catch (_) {}
  }

  static Future<String?> lerPreferenciaLocal(String chave) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final f = File('${dir.path}/pref_$chave.json');
      if (await f.exists()) return await f.readAsString();
    } catch (_) {}
    return null;
  }
}