import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class ServicoArquivoUniversal {
  static Future<void> compartilharOuBaixarPdf(Uint8List bytes, String nomeArquivo, String texto) async {
    try {
      final nomeLimpo = nomeArquivo.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
      final nomeFinal = nomeLimpo.toLowerCase().endsWith('.pdf') ? nomeLimpo : '$nomeLimpo.pdf';
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$nomeFinal');
      await file.writeAsBytes(bytes);
      await Share.shareXFiles([XFile(file.path)], text: texto);
    } catch (_) {
      final xfile = XFile.fromData(bytes, name: nomeArquivo, mimeType: 'application/pdf');
      await Share.shareXFiles([xfile], text: texto);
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