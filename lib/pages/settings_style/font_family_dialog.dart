// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/utils/app_font.dart';
import 'package:material_ui/material_ui.dart';

/// Lets the user type a font family or pick an installed one; with
/// [monospace], only fixed-width fonts are listed.
///
/// Returns the chosen family, an empty string to go back to the default
/// font, or null when cancelled.
Future<String?> showFontFamilyDialog(
  BuildContext context, {
  required String title,
  required String initialFamily,
  bool monospace = false,
}) => showDialog<String>(
  context: context,
  useRootNavigator: true,
  builder: (context) => _FontFamilyDialog(
    title: title,
    initialFamily: initialFamily,
    monospace: monospace,
  ),
);

class _FontFamilyDialog extends StatefulWidget {
  final String title;
  final String initialFamily;
  final bool monospace;

  const _FontFamilyDialog({
    required this.title,
    required this.initialFamily,
    required this.monospace,
  });

  @override
  State<_FontFamilyDialog> createState() => _FontFamilyDialogState();
}

class _FontFamilyDialogState extends State<_FontFamilyDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialFamily)
        ..selection = TextSelection(
          baseOffset: 0,
          extentOffset: widget.initialFamily.length,
        );
  late final Future<List<String>> _families = AppFont.installedFamilies(
    monospace: widget.monospace,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit(String family) => Navigator.of(context).pop(family.trim());

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    return AlertDialog(
      title: Text(widget.title),
      contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      content: SizedBox(
        width: 360,
        child: FutureBuilder<List<String>>(
          future: _families,
          builder: (context, snapshot) {
            final families = snapshot.data ?? const <String>[];
            final field = TextField(
              controller: _controller,
              autofocus: true,
              autocorrect: false,
              textInputAction: TextInputAction.done,
              onSubmitted: _submit,
              decoration: InputDecoration(
                hintText: l10n.fontFamilyHint,
                prefixIcon: families.isEmpty
                    ? null
                    : const Icon(Icons.search_outlined),
              ),
            );
            if (families.isEmpty) {
              return Column(mainAxisSize: .min, children: [field]);
            }
            return Column(
              mainAxisSize: .min,
              children: [
                field,
                const SizedBox(height: 8),
                SizedBox(
                  height: 320,
                  child: ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _controller,
                    builder: (context, value, _) {
                      final query = value.text.trim().toLowerCase();
                      // Show everything while the current choice is still
                      // the whole query, so the list is browsable on open.
                      final matches =
                          query.isEmpty ||
                              query == widget.initialFamily.toLowerCase()
                          ? families
                          : families
                                .where((f) => f.toLowerCase().contains(query))
                                .toList();
                      return ListView.builder(
                        itemCount: matches.length,
                        itemBuilder: (context, i) {
                          final family = matches[i];
                          final selected =
                              family.toLowerCase() ==
                              widget.initialFamily.toLowerCase();
                          return ListTile(
                            dense: true,
                            selected: selected,
                            title: Text(
                              family,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: selected
                                ? const Icon(Icons.check_outlined)
                                : null,
                            onTap: () => _submit(family),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(''),
          child: Text(l10n.reset),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        TextButton(
          onPressed: () => _submit(_controller.text),
          child: Text(l10n.ok),
        ),
      ],
    );
  }
}
