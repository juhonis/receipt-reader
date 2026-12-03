/// Explicit opt-in developer tool. Captures/reports may contain private data;
/// they never belong in application assets, tracked fixtures or ordinary logs.
import 'dart:convert';
import 'dart:io';

import 'src/capture_comparison.dart';

void main(List<String> args) {
  try {
    final options = <String, String>{};
    const allowed = {'capture', 'expected', 'output', 'item-top', 'price-left'};
    for (var index = 0; index < args.length; index += 2) {
      final flag = args[index];
      if (!flag.startsWith('--') ||
          index + 1 >= args.length ||
          !allowed.contains(flag.substring(2)) ||
          options.containsKey(flag.substring(2))) {
        throw const FormatException('Invalid arguments');
      }
      options[flag.substring(2)] = args[index + 1];
    }
    if (!{'capture', 'expected', 'output'}.every(options.containsKey)) {
      throw const FormatException('Missing required arguments');
    }
    Map<String, dynamic> read(String option) =>
        jsonDecode(File(options[option]!).readAsStringSync())
            as Map<String, dynamic>;
    final output = File(options['output']!);
    // Baselines, expected references and earlier results must stay immutable.
    if (output.existsSync())
      throw const FormatException('Output already exists');
    double? boundary(String option) =>
        options[option] == null ? null : double.parse(options[option]!);
    final report = compareCapture(
      read('capture'),
      read('expected'),
      itemTop: boundary('item-top'),
      priceColumnLeft: boundary('price-left'),
    );
    output.writeAsStringSync(comparisonJson(report));
    stdout.writeln(
      'Comparison written; automatic pass=${report['automaticPass']}.',
    );
  } catch (_) {
    // Paths, recognized content and parser exceptions stay out of terminal logs.
    stderr.writeln(
      'Comparison failed. Check arguments, input contracts and that '
      'the output does not exist. See docs/testing.md.',
    );
    exitCode = 2;
  }
}
