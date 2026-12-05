import 'dart:typed_data';
import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flashcard_app/core/database/local_database.dart';
import 'package:flashcard_app/features/grammar/data/models/grammar_model.dart';
import 'package:flashcard_app/features/grammar/data/models/grammar_example_model.dart';
import 'package:flashcard_app/features/grammar/data/models/grammar_progress_model.dart';

class GrammarExcelImportService {
  String _getCellValue(dynamic cell) {
    if (cell == null) return '';
    try {
      final value = cell.value;
      if (value == null) return '';
      return value.toString().trim();
    } catch (_) {
      return '';
    }
  }

  String _getValueFromRow(List<dynamic> row, int index) {
    if (index < row.length && row[index] != null) {
      return _getCellValue(row[index]);
    }
    return '';
  }

  /// Import cả 2 file: grammar và grammar_examples
  /// Trả về (số grammar, số example) đã import
  Future<({int grammars, int examples})> importBothFiles() async {
    // 1. Import file grammar
    final grammarResult = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'xls'],
      withData: true,
      dialogTitle: 'Chọn file Grammar',
    );
    if (grammarResult == null || grammarResult.files.isEmpty) {
      throw Exception('Không chọn file grammar');
    }

    final grammarBytes = grammarResult.files.first.bytes;
    if (grammarBytes == null) throw Exception('Không đọc được file grammar');

    final grammars = _parseGrammarExcel(Uint8List.fromList(grammarBytes));
    if (grammars.isEmpty) throw Exception('Không có grammar nào trong file');

    // 2. Import file examples
    final exampleResult = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'xls'],
      withData: true,
      dialogTitle: 'Chọn file Grammar Examples',
    );
    if (exampleResult == null || exampleResult.files.isEmpty) {
      throw Exception('Không chọn file examples');
    }

    final exampleBytes = exampleResult.files.first.bytes;
    if (exampleBytes == null) throw Exception('Không đọc được file examples');

    final examples = _parseExampleExcel(Uint8List.fromList(exampleBytes));

    // 3. Lưu vào local DB
    final localDb = LocalDatabase();
    await localDb.deleteAllGrammar(); // Xóa cũ trước khi import mới

    final grammarCount = await localDb.insertMultipleGrammar(grammars);
    final exampleCount = await localDb.insertMultipleGrammarExamples(examples);

    print('✅ Imported $grammarCount grammars, $exampleCount examples');
    return (grammars: grammarCount, examples: exampleCount);
  }

  List<Grammar> _parseGrammarExcel(Uint8List bytes) {
    final excel = Excel.decodeBytes(bytes);
    if (excel.tables.isEmpty) return [];

    final sheet = excel.tables[excel.tables.keys.first];
    if (sheet == null) return [];

    final result = <Grammar>[];
    int rowIndex = 0;

    for (final row in sheet.rows) {
      rowIndex++;
      if (rowIndex == 1) continue; // bỏ header

      if (row.isEmpty || row.every((c) => _getCellValue(c).isEmpty)) continue;

      try {
        final grammarId = _getValueFromRow(row, 0);
        final pattern = _getValueFromRow(row, 5);
        if (grammarId.isEmpty || pattern.isEmpty) continue;

        result.add(Grammar(
          grammarId: grammarId,
          jlptLevel: _nullIfEmpty(_getValueFromRow(row, 1)),
          deckLesson: _nullIfEmpty(_getValueFromRow(row, 2)),
          complexity: _nullIfEmpty(_getValueFromRow(row, 3)),
          register: _nullIfEmpty(_getValueFromRow(row, 4)),
          grammarPattern: pattern,
          meaningVi: _nullIfEmpty(_getValueFromRow(row, 6)),
          meaningEn: _nullIfEmpty(_getValueFromRow(row, 7)),
          connectionRules: _nullIfEmpty(_getValueFromRow(row, 8)),
          usageAndNuance: _nullIfEmpty(_getValueFromRow(row, 9)),
          applicationNotes: _nullIfEmpty(_getValueFromRow(row, 10)),
          similarGrammar: _nullIfEmpty(_getValueFromRow(row, 11)),
          tags: _nullIfEmpty(_getValueFromRow(row, 12)),
          examples: _nullIfEmpty(_getValueFromRow(row, 13)),
          sourceNote: _nullIfEmpty(_getValueFromRow(row, 14)),
        ));
      } catch (e) {
        print('⚠️ Lỗi parse grammar row $rowIndex: $e');
      }
    }
    return result;
  }

  List<GrammarExample> _parseExampleExcel(Uint8List bytes) {
    final excel = Excel.decodeBytes(bytes);
    if (excel.tables.isEmpty) return [];

    final sheet = excel.tables[excel.tables.keys.first];
    if (sheet == null) return [];

    final result = <GrammarExample>[];
    int rowIndex = 0;

    for (final row in sheet.rows) {
      rowIndex++;
      if (rowIndex == 1) continue;

      if (row.isEmpty || row.every((c) => _getCellValue(c).isEmpty)) continue;

      try {
        final grammarId = _getValueFromRow(row, 0);
        final jp = _getValueFromRow(row, 1);
        if (grammarId.isEmpty || jp.isEmpty) continue;

        result.add(GrammarExample(
          id: 0, // AUTOINCREMENT
          grammarId: grammarId,
          jp: jp,
          reading: _nullIfEmpty(_getValueFromRow(row, 2)),
          vi: _nullIfEmpty(_getValueFromRow(row, 3)),
          en: _nullIfEmpty(_getValueFromRow(row, 4)),
          note: _nullIfEmpty(_getValueFromRow(row, 5)),
          difficulty: _nullIfEmpty(_getValueFromRow(row, 6)),
          exampleType: _nullIfEmpty(_getValueFromRow(row, 7)),
          sortOrder: rowIndex,
        ));
      } catch (e) {
        print('⚠️ Lỗi parse example row $rowIndex: $e');
      }
    }
    return result;
  }

  String? _nullIfEmpty(String s) => s.isEmpty ? null : s;
}