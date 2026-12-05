// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'dart:typed_data';
import 'package:flutter/material.dart';

class ServicoArquivoUniversal {
  static Future<void> compartilharOuBaixarPdf(Uint8List bytes, String nomeArquivo, String texto) async {
    try {
      final nomeLimpo = nomeArquivo.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      final nomeFinal = nomeLimpo.toLowerCase().endsWith('.pdf') ? nomeLimpo : '$nomeLimpo.pdf';
      final blob = html.Blob([bytes], 'application/pdf');
      final url = html.Url.createObjectUrlFromBlob(blob);
      final anchor = html.AnchorElement(href: url)
        ..setAttribute('download', nomeFinal)
        ..style.display = 'none';
      html.document.body?.children.add(anchor);
      anchor.click();
      html.document.body?.children.remove(anchor);
      Future.delayed(const Duration(seconds: 2), () => html.Url.revokeObjectUrl(url));
    } catch (_) {}
  }
}

ImageProvider obterImagemProvider(String caminho) {
  return NetworkImage(caminho);
}

Widget obterWidgetImagemArquivo(String caminho, {double? width, double? height, BoxFit fit = BoxFit.cover}) {
  return Image.network(caminho, width: width, height: height, fit: fit, errorBuilder: (_, __, ___) => const Icon(Icons.image));
}