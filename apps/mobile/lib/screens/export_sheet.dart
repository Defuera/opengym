import 'package:flutter/material.dart';

import '../app/deps.dart';
import '../csv_export.dart';
import '../theme.dart';
import '../widgets/og_button.dart';
import '../widgets/og_sheet.dart';

/// The Export sheet of Settings: "Last month" or "Everything". It builds the
/// CSV from the sessions on the phone and opens the share sheet. With no
/// session in the period it says so and shares nothing.
Future<void> showExportSheet(BuildContext context, AppDeps deps) {
  return showOgSheet<void>(
    context,
    (BuildContext ctx) => _ExportBody(deps: deps),
    title: 'Export exercises',
  );
}

class _ExportBody extends StatefulWidget {
  const _ExportBody({required this.deps});

  final AppDeps deps;

  @override
  State<_ExportBody> createState() => _ExportBodyState();
}

class _ExportBodyState extends State<_ExportBody> {
  String? _message;
  bool _busy = false;

  Future<void> _export(int? days) async {
    if (_busy) {
      return;
    }
    final CsvExport? out = buildCsvExport(widget.deps.store.sessions, now: DateTime.now(), days: days);
    if (out == null) {
      setState(() => _message = 'Nothing to export for this period.');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await widget.deps.sharer.shareTextFile(name: out.name, content: out.content);
      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _message = 'Could not open the share sheet.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text('A CSV file with one row per set.', style: OG.muted()),
        const SizedBox(height: 16),
        OgButton(
          key: const ValueKey<String>('export-month'),
          onPressed: () => _export(30),
          child: const Text('Last month'),
        ),
        const SizedBox(height: 8),
        OgButton(
          key: const ValueKey<String>('export-all'),
          onPressed: () => _export(null),
          child: const Text('Everything'),
        ),
        if (_message != null) ...<Widget>[
          const SizedBox(height: 12),
          Text(_message!, key: const ValueKey<String>('export-message'), style: OG.muted()),
        ],
      ],
    );
  }
}
