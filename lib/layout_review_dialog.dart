import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:receipt_parser/receipt_parser.dart';

import 'l10n/generated/app_localizations.dart';
import 'receipt_evidence_painter.dart';

class LayoutReviewDialog extends StatefulWidget {
  const LayoutReviewDialog({
    super.key,
    required this.contextData,
    required this.image,
    this.highlights = const [],
    this.manual = false,
  });
  final bool manual;
  final ReceiptParseContext contextData;
  final ui.Image image;
  final List<OcrWord> highlights;
  @override
  State<LayoutReviewDialog> createState() => _LayoutReviewDialogState();
}

class _LayoutReviewDialogState extends State<LayoutReviewDialog> {
  late double _top =
      (widget.contextData.itemTop / widget.contextData.page.height).clamp(
        0,
        .99,
      );
  late double _left =
      (widget.contextData.priceColumnLeft / widget.contextData.page.width)
          .clamp(.01, .99);
  bool _showWords = true;
  ReceiptDraft? _candidate;
  bool _selectPrice = false;

  void _placeBoundary(Offset position, Size size) {
    final page = widget.contextData.page;
    final source = Size(page.width.toDouble(), page.height.toDouble());
    final fit = applyBoxFit(BoxFit.contain, source, size);
    final bounds = Alignment.center.inscribe(
      fit.destination,
      Offset.zero & size,
    );
    if (!bounds.contains(position)) return;
    final point = (position - bounds.topLeft) / (bounds.width / source.width);
    final matches = page.words
        .where(
          (word) => Rect.fromLTRB(
            word.box.left,
            word.box.top,
            word.box.right,
            word.box.bottom,
          ).contains(point),
        )
        .toList();
    final word = matches.length == 1 ? matches.single : null;
    final line = word == null
        ? null
        : ReceiptBands(page).bands.firstWhere((band) => band.contains(word));
    setState(() {
      _candidate = null;
      if (_selectPrice) {
        var edge = point.dx;
        if (word != null && line != null) {
          var index = line.indexOf(word);
          while (index > 0 &&
              RegExp(r'^[\d,.]+$').hasMatch(line[index - 1].text) &&
              line[index].box.left - line[index - 1].box.right <=
                  word.box.height &&
              (RegExp(r'[,.]$').hasMatch(line[index - 1].text) ||
                  RegExp(r'^[,.]').hasMatch(line[index].text))) {
            index--;
          }
          edge = line[index].box.left - word.box.height * .25;
        }
        _left = (edge / page.width).clamp(.01, .99);
      } else {
        final edge = line == null
            ? point.dy
            : line
                      .map((item) => item.box.top)
                      .reduce(
                        (first, second) => first < second ? first : second,
                      ) -
                  1;
        _top = (edge / page.height).clamp(0, .99);
        _selectPrice = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context)!;
    final page = widget.contextData.page;
    final phone = MediaQuery.sizeOf(context).width < 600;
    return AlertDialog(
      scrollable: true,
      insetPadding: phone
          ? EdgeInsets.zero
          : const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: Text(widget.manual ? s.ocrCheckBoundaries : s.layoutReviewTitle),
      content: SizedBox(
        width: 760,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.manual)
              Text(s.ocrManualDefaults)
            else if (!phone)
              Text(s.layoutReviewHint),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: Text(s.ocrFirstItem),
                  selected: !_selectPrice,
                  onSelected: (_) => setState(() => _selectPrice = false),
                ),
                ChoiceChip(
                  label: Text(s.ocrPriceColumn),
                  selected: _selectPrice,
                  onSelected: (_) => setState(() => _selectPrice = true),
                ),
              ],
            ),
            Text(_selectPrice ? s.ocrTapPrice : s.ocrTapItem),
            SizedBox(
              height: (MediaQuery.sizeOf(context).height * .42).clamp(160, 420),
              child: InteractiveViewer(
                minScale: 1,
                maxScale: 8,
                child: LayoutBuilder(
                  builder: (context, constraints) => GestureDetector(
                    key: const Key('layout-tap-target'),
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (details) => _placeBoundary(
                      details.localPosition,
                      constraints.biggest,
                    ),
                    child: SizedBox.expand(
                      child: CustomPaint(
                        key: const Key('layout-overlay'),
                        painter: ReceiptLayoutPainter(
                          widget.image,
                          page,
                          _top * page.height,
                          _left * page.width,
                          widget.highlights,
                          _showWords,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            CheckboxListTile(
              title: Text(s.layoutWordBoxes),
              value: _showWords,
              onChanged: (value) => setState(() {
                _showWords = value ?? false;
              }),
            ),
            Text(s.ocrItemTop),
            Slider(
              key: const Key('repair-item-top'),
              value: _top,
              min: 0,
              max: .99,
              onChanged: (value) => setState(() {
                _top = value;
                _candidate = null;
              }),
            ),
            Text(s.ocrPriceLeft),
            Slider(
              key: const Key('repair-price-left'),
              value: _left,
              min: .01,
              max: .99,
              onChanged: (value) => setState(() {
                _left = value;
                _candidate = null;
              }),
            ),
            OutlinedButton(
              key: const Key('preview-layout'),
              onPressed: () => setState(() {
                _candidate = parseReceipt(
                  page,
                  itemTop: _top * page.height,
                  priceColumnLeft: _left * page.width,
                );
              }),
              child: Text(s.layoutPreview),
            ),
            if (_candidate case final candidate?) ...[
              Text(
                s.layoutPreviewSummary(
                  candidate.rows.length,
                  candidate.findings.length,
                  candidate.evidenceCoverage!.unassignedWords.length,
                ),
              ),
              if (candidate.printedTotal != null)
                Text(
                  s.layoutPreviewTotal(formatCents(candidate.printedTotal!)),
                ),
              for (final row in candidate.rows)
                Text('${row.name}: ${formatCents(row.cents)}'),
              if (!widget.manual) Text(s.layoutFreshReviewHint),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s.closeEvidence),
        ),
        FilledButton(
          key: const Key('open-layout-review'),
          onPressed: _candidate == null
              ? null
              : () => Navigator.pop(context, _candidate),
          child: Text(widget.manual ? s.ocrUseLayout : s.layoutOpenFresh),
        ),
      ],
    );
  }
}
