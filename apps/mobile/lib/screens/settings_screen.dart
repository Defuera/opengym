import 'package:flutter/material.dart';

import '../app/deps.dart';
import '../stores/connection_store.dart';
import '../theme.dart';
import '../widgets/og_icon_button.dart';
import '../widgets/og_button.dart';
import 'coach_model_screen.dart';
import 'export_sheet.dart';
import 'import_screen.dart';
import 'tracker_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.deps});

  final AppDeps deps;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  @override
  Widget build(BuildContext context) {
    final ConnectionStore c = widget.deps.connection;
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[c, widget.deps.outbox]),
      builder: (BuildContext context, Widget? child) {
        return Scaffold(
          body: SafeArea(
            child: Column(
              children: <Widget>[
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          OgIconButton(
                            icon: Icons.chevron_left,
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                              child: Text('Settings', style: OG.display(32))),
                        ],
                      ),
                      const SizedBox(height: 18),
                      OgButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (BuildContext c) => TrackerScreen(
                              source: widget.deps.tracker,
                              sync: widget.deps.trackerSync,
                              writer: widget.deps.trackerWriter,
                            ),
                          ),
                        ),
                        child: const Text('Health app and trackers'),
                      ),
                      const SizedBox(height: 18),
                      if (widget.deps.outbox.parkedCount > 0) ...<Widget>[
                        const SizedBox(height: 14),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                widget.deps.outbox.parkedCount == 1
                                    ? '1 change could not be sent'
                                    : '${widget.deps.outbox.parkedCount} changes could not be sent',
                              ),
                            ),
                            TextButton(
                              onPressed: () => widget.deps.outbox.retryParked(),
                              child: const Text('Try again'),
                            ),
                          ],
                        ),
                      ],
                      OgButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (BuildContext _) => CoachModelScreen(
                                store: widget.deps.aiModel, connection: c),
                          ),
                        ),
                        child: const Text('Coach model'),
                      ),
                      const SizedBox(height: 18),
                      OgButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (BuildContext _) => ImportScreen(deps: widget.deps),
                          ),
                        ),
                        child: const Text('Import'),
                      ),
                      const SizedBox(height: 18),
                      OgButton(
                        onPressed: () => showExportSheet(context, widget.deps),
                        child: const Text('Export'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
