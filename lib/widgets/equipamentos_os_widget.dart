import 'package:flutter/material.dart';
import '../app_base.dart';

/// Gera resumo textual limpo dos equipamentos e itens cadastrados (sem valores monetários)
String resumirEquipamentosEItensTexto(List<EquipamentoRelatorio> equipamentos) {
  final buf = StringBuffer();
  for (int i = 0; i < equipamentos.length; i++) {
    final eq = equipamentos[i];
    buf.writeln('Equipamento ${i + 1}: ${eq.tituloResumo}${eq.fichaTecnicaResumo.isNotEmpty ? " (${eq.fichaTecnicaResumo})" : ""}');
    if (eq.itens.isEmpty) {
      buf.writeln('  • Sem itens/peças lançados ainda');
    } else {
      for (final it in eq.itens) {
        final qStr = (it.quantidade % 1 == 0) ? it.quantidade.toInt().toString() : it.quantidade.toString();
        buf.writeln('  • ${qStr}x ${it.descricao}');
      }
    }
  }
  return buf.toString().trim();
}

/// Modal reutilizável para adicionar ou editar um equipamento individual
Future<EquipamentoRelatorio?> abrirModalEquipamentoOS(
  BuildContext context, {
  EquipamentoRelatorio? equipamentoEdit,
}) async {
  final bool isEd = equipamentoEdit != null;
  final tipoC = TextEditingController(text: isEd ? equipamentoEdit.tipo : '');
  final marcaC = TextEditingController(text: isEd && equipamentoEdit.marca != '-' ? equipamentoEdit.marca : '');
  final modeloC = TextEditingController(text: isEd && equipamentoEdit.modelo != '-' ? equipamentoEdit.modelo : '');
  final potenciaC = TextEditingController(text: isEd && equipamentoEdit.potencia != '-' ? equipamentoEdit.potencia : '');
  final tensaoC = TextEditingController(text: isEd && equipamentoEdit.tensao != '-' ? equipamentoEdit.tensao : '');

  return showDialog<EquipamentoRelatorio>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: corCardFundo,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: corCianoEletrico),
      ),
      title: Text(
        isEd ? '✏️ Editar Equipamento' : '⚙️ Adicionar Equipamento',
        style: const TextStyle(color: corCianoEletrico, fontSize: 15.5, fontWeight: FontWeight.bold),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: tipoC,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Tipo / Identificação (Ex: Bomba 1, Motor, Sauna) *', isDense: true),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: marcaC,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Marca (Ex: WEG, Dancor, Schneider)', isDense: true),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: modeloC,
              decoration: const InputDecoration(labelText: 'Modelo / Série', isDense: true),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: potenciaC,
                    decoration: const InputDecoration(labelText: 'Potência (Ex: 2 CV)', isDense: true),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: tensaoC,
                    decoration: const InputDecoration(labelText: 'Tensão (Ex: 220V)', isDense: true),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancelar', style: TextStyle(color: Colors.grey)),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: corCianoEletrico, foregroundColor: Colors.black),
          onPressed: () {
            final t = tipoC.text.trim();
            if (t.isEmpty) return;
            final eqSalvo = EquipamentoRelatorio(
              id: isEd ? equipamentoEdit.id : null,
              tipo: t,
              marca: marcaC.text.trim().isEmpty ? '-' : marcaC.text.trim(),
              modelo: modeloC.text.trim().isEmpty ? '-' : modeloC.text.trim(),
              potencia: potenciaC.text.trim().isEmpty ? '-' : potenciaC.text.trim(),
              tensao: tensaoC.text.trim().isEmpty ? '-' : tensaoC.text.trim(),
              itens: isEd ? equipamentoEdit.itens : <ItemServico>[],
            );
            for (final it in eqSalvo.itens) {
              it.equipamentoId = eqSalvo.id;
              it.equipamentoNome = eqSalvo.tituloResumo;
            }
            Navigator.pop(ctx, eqSalvo);
          },
          child: Text(isEd ? 'Salvar' : 'Adicionar', style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
    ),
  );
}

/// Modal reutilizável para adicionar ou editar item/serviço vinculado a um equipamento específico
Future<ItemServico?> abrirModalItemEquipamentoOS(
  BuildContext context, {
  required EquipamentoRelatorio equipamento,
  ItemServico? itemEdit,
  bool permitirValorUnitario = false,
}) async {
  final bool isEd = itemEdit != null;
  final descC = TextEditingController(text: isEd ? itemEdit.descricao : '');
  final qtdC = TextEditingController(
    text: isEd
        ? (itemEdit.quantidade % 1 == 0 ? itemEdit.quantidade.toInt().toString() : itemEdit.quantidade.toString())
        : '1',
  );
  final valC = TextEditingController(
    text: isEd && itemEdit.valorUnitario > 0 ? itemEdit.valorUnitario.toStringAsFixed(2) : '',
  );

  return showDialog<ItemServico>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: corCardFundo,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Colors.amberAccent),
      ),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isEd ? '✏️ Editar Item do Equipamento' : '➕ Adicionar Item / Serviço',
            style: const TextStyle(color: Colors.amberAccent, fontSize: 15, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 2),
          Text(
            'Equipamento: ${equipamento.tituloResumo}',
            style: const TextStyle(color: corCianoSuave, fontSize: 11.5),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: descC,
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Peça ou Serviço *',
                hintText: 'Ex: Troca de rolamento 6204, selo mecânico, rebobinamento...',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: qtdC,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Quantidade', isDense: true),
                  ),
                ),
                if (permitirValorUnitario) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: valC,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Valor Unit. (R\$)', isDense: true),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancelar', style: TextStyle(color: Colors.grey)),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: Colors.amberAccent, foregroundColor: Colors.black),
          onPressed: () {
            final d = descC.text.trim();
            if (d.isEmpty) return;
            final q = double.tryParse(qtdC.text.replaceAll(',', '.')) ?? 1.0;
            final v = permitirValorUnitario
                ? (double.tryParse(valC.text.replaceAll(',', '.')) ?? 0.0)
                : (isEd ? itemEdit.valorUnitario : 0.0);
            Navigator.pop(
              ctx,
              ItemServico(
                descricao: d,
                quantidade: q > 0 ? q : 1.0,
                valorUnitario: v,
                equipamentoId: equipamento.id,
                equipamentoNome: equipamento.tituloResumo,
              ),
            );
          },
          child: Text(isEd ? 'Salvar' : 'Adicionar', style: const TextStyle(fontWeight: FontWeight.bold)),
        ),
      ],
    ),
  );
}

/// Seção reutilizável para gerenciar múltiplos equipamentos + itens vinculados em Bancada e Campo
class SecaoEquipamentosOS extends StatelessWidget {
  final List<EquipamentoRelatorio> equipamentos;
  final bool podeEditar;
  final bool exibirValores;
  final Future<void> Function(List<EquipamentoRelatorio> atualizados) onAlterar;

  const SecaoEquipamentosOS({
    super.key,
    required this.equipamentos,
    required this.podeEditar,
    required this.onAlterar,
    this.exibirValores = false,
  });

  @override
  Widget build(BuildContext context) {
    final totalItens = equipamentos.fold<int>(0, (acc, e) => acc + e.itens.length);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                'Equipamentos (${equipamentos.length})${totalItens > 0 ? " • $totalItens item(ns)" : ""}:',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: corCianoEletrico),
              ),
            ),
            if (podeEditar)
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: corCianoEletrico,
                  foregroundColor: Colors.black,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                ),
                icon: const Icon(Icons.add, size: 13),
                label: const Text('+ Equipamento', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                onPressed: () async {
                  final novo = await abrirModalEquipamentoOS(context);
                  if (novo != null) {
                    final lista = List<EquipamentoRelatorio>.from(equipamentos)..add(novo);
                    await onAlterar(lista);
                  }
                },
              ),
          ],
        ),
        if (equipamentos.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              'Nenhum equipamento cadastrado ainda.',
              style: TextStyle(fontSize: 10.5, color: Colors.grey),
            ),
          )
        else ...[
          const SizedBox(height: 6),
          ...equipamentos.asMap().entries.map((entry) {
            final idx = entry.key;
            final eq = entry.value;
            return Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF142030),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: corCianoSuave.withOpacity(0.45)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.settings_rounded, size: 14, color: corCianoEletrico),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          '${idx + 1}. ${eq.tituloResumo}',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: corTextoClaro),
                        ),
                      ),
                      if (podeEditar) ...[
                        InkWell(
                          onTap: () async {
                            final item = await abrirModalItemEquipamentoOS(
                              context,
                              equipamento: eq,
                              permitirValorUnitario: exibirValores,
                            );
                            if (item != null) {
                              eq.itens.add(item);
                              await onAlterar(List<EquipamentoRelatorio>.from(equipamentos));
                            }
                          },
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.amberAccent.withOpacity(0.18),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: Colors.amberAccent, width: 0.8),
                            ),
                            child: const Text('+ Item', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.bold, color: Colors.amberAccent)),
                          ),
                        ),
                        const SizedBox(width: 4),
                        InkWell(
                          onTap: () async {
                            final ed = await abrirModalEquipamentoOS(context, equipamentoEdit: eq);
                            if (ed != null) {
                              final lista = List<EquipamentoRelatorio>.from(equipamentos);
                              lista[idx] = ed;
                              await onAlterar(lista);
                            }
                          },
                          child: const Padding(
                            padding: EdgeInsets.all(3),
                            child: Icon(Icons.edit, size: 14, color: corCianoSuave),
                          ),
                        ),
                        InkWell(
                          onTap: () async {
                            final lista = List<EquipamentoRelatorio>.from(equipamentos)..removeAt(idx);
                            await onAlterar(lista);
                          },
                          child: const Padding(
                            padding: EdgeInsets.all(3),
                            child: Icon(Icons.delete_outline, size: 14, color: Colors.redAccent),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (eq.fichaTecnicaResumo.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2, left: 19),
                      child: Text(
                        eq.fichaTecnicaResumo,
                        style: const TextStyle(fontSize: 10, color: Colors.white60),
                      ),
                    ),
                  if (eq.itens.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    ...eq.itens.asMap().entries.map((itEntry) {
                      final itIdx = itEntry.key;
                      final it = itEntry.value;
                      final qStr = (it.quantidade % 1 == 0) ? it.quantidade.toInt().toString() : it.quantidade.toString();
                      return Padding(
                        padding: const EdgeInsets.only(left: 16, top: 2),
                        child: Row(
                          children: [
                            const Text('• ', style: TextStyle(color: Colors.amberAccent, fontSize: 11, fontWeight: FontWeight.bold)),
                            Expanded(
                              child: Text(
                                '${qStr}x ${it.descricao}${exibirValores && it.valorUnitario > 0 ? " (R\$ ${it.valorUnitario.toStringAsFixed(2)})" : ""}',
                                style: const TextStyle(fontSize: 10.5, color: corTextoClaro),
                              ),
                            ),
                            if (podeEditar) ...[
                              InkWell(
                                onTap: () async {
                                  final edIt = await abrirModalItemEquipamentoOS(
                                    context,
                                    equipamento: eq,
                                    itemEdit: it,
                                    permitirValorUnitario: exibirValores,
                                  );
                                  if (edIt != null) {
                                    eq.itens[itIdx] = edIt;
                                    await onAlterar(List<EquipamentoRelatorio>.from(equipamentos));
                                  }
                                },
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 3),
                                  child: Icon(Icons.edit, size: 12, color: corCianoSuave),
                                ),
                              ),
                              InkWell(
                                onTap: () async {
                                  eq.itens.removeAt(itIdx);
                                  await onAlterar(List<EquipamentoRelatorio>.from(equipamentos));
                                },
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 2),
                                  child: Icon(Icons.close, size: 12, color: Colors.redAccent),
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    }),
                  ] else
                    const Padding(
                      padding: EdgeInsets.only(left: 19, top: 3),
                      child: Text('Sem peças/serviços vinculados a este equipamento.', style: TextStyle(fontSize: 9.8, color: Colors.grey)),
                    ),
                ],
              ),
            );
          }),
        ],
      ],
    );
  }
}