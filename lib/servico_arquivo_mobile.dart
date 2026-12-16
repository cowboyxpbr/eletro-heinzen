import 'package:flutter/services.dart';
import 'package:flutter_email_sender/flutter_email_sender.dart';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class ServicoArquivoUniversal {
  static Future<void> compartilharOuBaixarArquivo(
    Uint8List bytes,
    String nomeArquivo,
    String mimeType,
    String texto,
  ) async {
    final nomeLimpo = nomeArquivo.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$nomeLimpo');
      await file.writeAsBytes(bytes);
      await Share.shareXFiles([XFile(file.path, mimeType: mimeType)], text: texto);
    } catch (_) {
      final xfile = XFile.fromData(bytes, name: nomeLimpo, mimeType: mimeType);
      await Share.shareXFiles([xfile], text: texto);
    }
  }

  static Future<void> compartilharVariosArquivos(
    List<Map<String, dynamic>> arquivos,
    String texto, {
    String? assunto,
  }) async {
    final List<XFile> xfiles = [];
    try {
      final dir = await getTemporaryDirectory();
      for (final a in arquivos) {
        final nomeLimpo = (a['nome'] as String).replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
        final bytes = a['bytes'] as Uint8List;
        final mime = (a['mime'] ?? 'application/octet-stream').toString();
        final file = File('${dir.path}/$nomeLimpo');
        await file.writeAsBytes(bytes);
        xfiles.add(XFile(file.path, mimeType: mime));
      }
      if (xfiles.isNotEmpty) {
        await Share.shareXFiles(xfiles, text: texto, subject: assunto);
      }
    } catch (_) {
      for (final a in arquivos) {
        xfiles.add(XFile.fromData(a['bytes'] as Uint8List, name: a['nome'] as String, mimeType: (a['mime'] ?? 'application/octet-stream').toString()));
      }
      if (xfiles.isNotEmpty) {
        await Share.shareXFiles(xfiles, text: texto, subject: assunto);
      }
    }
  }

  static Future<void> compartilharOuBaixarPdf(Uint8List bytes, String nomeArquivo, String texto) async {
    final nomeFinal = nomeArquivo.toLowerCase().endsWith('.pdf') ? nomeArquivo : '$nomeArquivo.pdf';
    await compartilharOuBaixarArquivo(bytes, nomeFinal, 'application/pdf', texto);
  }

  static const MethodChannel _zapChannel = MethodChannel('com.eletroheinzen/whatsapp');

  static Future<void> compartilharWhatsApp({
    required String telefone,
    required String texto,
    required List<Map<String, dynamic>> arquivos,
  }) async {
    final cleanPhone = telefone.replaceAll(RegExp(r'[^0-9]'), '');
    final fullPhone = cleanPhone.startsWith('55') ? cleanPhone : '55$cleanPhone';

    final dir = await getTemporaryDirectory();
    final List<String> caminhos = [];
    for (final a in arquivos) {
      final nomeLimpo = (a['nome'] as String).replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      final bytes = a['bytes'] as Uint8List;
      final file = File('${dir.path}/$nomeLimpo');
      await file.writeAsBytes(bytes);
      caminhos.add(file.path);
    }

    try {
      final ok = await _zapChannel.invokeMethod<bool>('enviarWhatsAppDireto', {
        'telefone': fullPhone,
        'texto': texto,
        'caminhos': caminhos,
      });
      if (ok != true) {
        await compartilharVariosArquivos(arquivos, texto);
      }
    } catch (_) {
      // Fallback seguro caso o canal nativo nao responda
      await compartilharVariosArquivos(arquivos, texto);
    }
  }
  static Future<void> enviarEmailComAnexos({
    required List<String> destinatarios,
    required String assunto,
    required String corpo,
    required List<Map<String, dynamic>> arquivos,
  }) async {
    final List<String> attachmentPaths = [];
    try {
      final dir = await getTemporaryDirectory();
      for (final a in arquivos) {
        final nomeLimpo = (a['nome'] as String).replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
        final bytes = a['bytes'] as Uint8List;
        final file = File('${dir.path}/$nomeLimpo');
        await file.writeAsBytes(bytes);
        attachmentPaths.add(file.path);
      }
      final email = Email(
        body: corpo,
        subject: assunto,
        recipients: destinatarios,
        attachmentPaths: attachmentPaths,
        isHTML: false,
      );
      await FlutterEmailSender.send(email);
    } catch (_) {
      // Fallback seguro caso o aparelho nao possua cliente compativel com Intent
      await compartilharVariosArquivos(arquivos, corpo, assunto: assunto);
    }
  }
  static Future<Map<String, dynamic>?> selecionarCertificadoPfx() async {
    return null;
  }
}

ImageProvider obterImagemProvider(String caminho) => FileImage(File(caminho));

Widget obterWidgetImagemArquivo(String caminho, {double? width, double? height, BoxFit fit = BoxFit.cover}) {
  return Image.file(File(caminho), width: width, height: height, fit: fit);
}