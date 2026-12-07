import 'package:flutter/material.dart';

import '../theme.dart';
import 'og_button.dart';

/// The solid row that opens a form: a label and a chevron, no text field.
class NewKindRow extends StatelessWidget {
  const NewKindRow({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return OgButton(
      onPressed: onTap,
      radius: 20,
      minHeight: 64,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      alignment: Alignment.centerLeft,
      child: Row(
        children: <Widget>[
          Expanded(child: Text(label, style: OG.body().copyWith(fontWeight: FontWeight.w700))),
          const Icon(Icons.chevron_right, size: 28, color: OG.ink),
        ],
      ),
    );
  }
}
