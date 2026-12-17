import 'package:http/http.dart' as http;
import 'dart:convert';
import 'package:url_launcher/url_launcher.dart';
// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:html' as html;
import 'dart:typed_data';
import 'package:flutter/material.dart';

class ServicoArquivoUniversal {
  static Future<void> compartilharOuBaixarArquivo(
    Uint8List bytes,
    String nomeArquivo,
    String mimeType,
    String texto,
  ) async {
    try {
      final nomeLimpo = nomeArquivo.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      final blob = html.Blob([bytes], mimeType);
      final url = html.Url.createObjectUrlFromBlob(blob);
      final anchor = html.AnchorElement(href: url)
        ..setAttribute('download', nomeLimpo)
        ..style.display = 'none';
      html.document.body?.children.add(anchor);
      anchor.click();
      html.document.body?.children.remove(anchor);
      Future.delayed(const Duration(seconds: 2), () => html.Url.revokeObjectUrl(url));
    } catch (_) {}
  }

  static Future<void> compartilharVariosArquivos(
    List<Map<String, dynamic>> arquivos,
    String texto, {
    String? assunto,
  }) async {
    for (final a in arquivos) {
      await compartilharOuBaixarArquivo(
        a['bytes'] as Uint8List,
        a['nome'] as String,
        (a['mime'] ?? 'application/octet-stream').toString(),
        texto,
      );
      await Future.delayed(const Duration(milliseconds: 450));
    }
  }

  static Future<void> compartilharOuBaixarPdf(Uint8List bytes, String nomeArquivo, String texto) async {
    final nomeFinal = nomeArquivo.toLowerCase().endsWith('.pdf') ? nomeArquivo : '$nomeArquivo.pdf';
    await compartilharOuBaixarArquivo(bytes, nomeFinal, 'application/pdf', texto);
  }

  static Future<void> compartilharWhatsApp({
    required String telefone,
    required String texto,
    required List<Map<String, dynamic>> arquivos,
  }) async {
    // 1. Baixa os arquivos PDF reais para a barra de downloads
    for (final a in arquivos) {
      await compartilharOuBaixarArquivo(
        a['bytes'] as Uint8List,
        a['nome'] as String,
        (a['mime'] ?? 'application/pdf').toString(),
        '',
      );
      await Future.delayed(const Duration(milliseconds: 300));
    }

    // 2. Prioriza o aplicativo WhatsApp Desktop instalado no Windows via protocolo nativo whatsapp://
    final cleanPhone = telefone.replaceAll(RegExp(r'[^0-9]'), '');
    final fullPhone = cleanPhone.startsWith('55') ? cleanPhone : '55$cleanPhone';

    final uriAppDesktop = Uri.parse(
      'whatsapp://send?phone=$fullPhone&text=${Uri.encodeComponent(texto)}',
    );
    final uriWebFallback = Uri.parse(
      'https://web.whatsapp.com/send?phone=$fullPhone&text=${Uri.encodeComponent(texto)}',
    );

    bool abriuApp = false;
    try {
      abriuApp = await launchUrl(uriAppDesktop, mode: LaunchMode.externalApplication);
    } catch (_) {}

    if (!abriuApp) {
      await launchUrl(uriWebFallback, mode: LaunchMode.externalApplication);
    }
  }
  static Future<void> enviarEmailComAnexos({
    required List<String> destinatarios,
    required String assunto,
    required String corpo,
    required List<Map<String, dynamic>> arquivos,
  }) async {
    // 1. Tenta envio 100% direto via servidor Vercel (1 CLIQUE COM ANEXOS REAIS)
    try {
      final payload = {
        'to': destinatarios,
        'subject': assunto,
        'body': corpo,
        'attachments': arquivos.map((a) {
          final bytes = a['bytes'] as Uint8List;
          return {
            'name': a['nome'],
            'base64': base64Encode(bytes),
            'mime': (a['mime'] ?? 'application/pdf').toString(),
          };
        }).toList(),
      };

      final resp = await http.post(
        Uri.parse('/api/enviar-email'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      ).timeout(const Duration(seconds: 20));

      if (resp.statusCode == 200) {
        final dec = jsonDecode(resp.body);
        if (dec is Map && dec['ok'] == true) {
          return; // Enviado com sucesso direto via servidor com anexos reais!
        }
      }
    } catch (_) {}

    // 2. Fallback transparente caso a senha de app da Vercel ainda nao esteja configurada:
    // Baixa os PDFs reais nomeados e abre o Gmail Web com destinatario, assunto e corpo oficial (zero links)
    for (final a in arquivos) {
      await compartilharOuBaixarArquivo(
        a['bytes'] as Uint8List,
        a['nome'] as String,
        (a['mime'] ?? 'application/pdf').toString(),
        '',
      );
      await Future.delayed(const Duration(milliseconds: 300));
    }
    final dest = destinatarios.join(', ');
    final urlGmail = Uri.parse(
      'https://mail.google.com/mail/?view=cm&fs=1&authuser=eletroheinzen@gmail.com&to=${Uri.encodeComponent(dest)}&su=${Uri.encodeComponent(assunto)}&body=${Uri.encodeComponent(corpo)}',
    );
    await launchUrl(urlGmail, mode: LaunchMode.externalApplication);
  }
  static Future<Map<String, dynamic>?> selecionarCertificadoPfx() async {
    final completer = Completer<Map<String, dynamic>?>();
    final input = html.FileUploadInputElement()..accept = '.pfx,.p12';
    input.onChange.listen((_) {
      final files = input.files;
      if (files == null || files.isEmpty) {
        if (!completer.isCompleted) completer.complete(null);
        return;
      }
      final file = files.first;
      final reader = html.FileReader();
      reader.readAsArrayBuffer(file);
      reader.onLoadEnd.listen((_) {
        final res = reader.result;
        if (res is Uint8List) {
          if (!completer.isCompleted) completer.complete({'nome': file.name, 'bytes': res});
        } else if (res is ByteBuffer) {
          if (!completer.isCompleted) completer.complete({'nome': file.name, 'bytes': res.asUint8List()});
        } else {
          if (!completer.isCompleted) completer.complete(null);
        }
      });
    });
    input.click();
    return completer.future.timeout(const Duration(minutes: 2), onTimeout: () => null);
  }
}

ImageProvider obterImagemProvider(String caminho) => NetworkImage(caminho);

Widget obterWidgetImagemArquivo(String caminho, {double? width, double? height, BoxFit fit = BoxFit.cover}) {
  return Image.network(caminho, width: width, height: height, fit: fit, errorBuilder: (_, __, ___) => const Icon(Icons.image));
}