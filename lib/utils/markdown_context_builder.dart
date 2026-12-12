// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/utils/platform_infos.dart';
import 'package:hermes/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:material_ui/material_ui.dart';

class MarkdownContextBuilder extends StatelessWidget {
  final EditableTextState editableTextState;
  final TextEditingController controller;
  final VoidCallback? onPasteImage;

  const MarkdownContextBuilder({
    required this.editableTextState,
    required this.controller,
    this.onPasteImage,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final value = editableTextState.textEditingValue;
    final selectedText = value.selection.textInside(value.text);
    final buttonItems = editableTextState.contextMenuButtonItems;
    final l10n = L10n.of(context);
    final showFormatting = selectedText.isNotEmpty || PlatformInfos.isDesktop;

    void wrap(String before, [String? after]) {
      after ??= before;
      final selection = value.selection;
      if (!selection.isValid) return;
      final cursor = selectedText.isEmpty
          ? selection.start + before.length
          : selection.start +
                before.length +
                selectedText.length +
                after.length;
      controller.value = TextEditingValue(
        text: value.text.replaceRange(
          selection.start,
          selection.end,
          '$before$selectedText$after',
        ),
        selection: TextSelection.collapsed(offset: cursor),
      );
      ContextMenuController.removeAny();
    }

    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: editableTextState.contextMenuAnchors,
      buttonItems: [
        ...buttonItems,
        if (onPasteImage != null)
          ContextMenuButtonItem(
            label: l10n.pasteImage,
            onPressed: () {
              ContextMenuController.removeAny();
              onPasteImage!();
            },
          ),
        if (selectedText.isNotEmpty)
          ContextMenuButtonItem(
            label: l10n.link,
            onPressed: () async {
              final input = await showTextInputDialog(
                context: context,
                title: l10n.addLink,
                okLabel: l10n.ok,
                cancelLabel: l10n.cancel,
                validator: (text) {
                  if (text.isEmpty) {
                    return l10n.pleaseFillOut;
                  }
                  try {
                    text.startsWith('http') ? Uri.parse(text) : Uri.https(text);
                  } catch (_) {
                    return l10n.invalidUrl;
                  }
                  return null;
                },
                hintText: 'www...',
                keyboardType: TextInputType.url,
              );
              final urlString = input;
              if (urlString == null) return;
              final url = urlString.startsWith('http')
                  ? Uri.parse(urlString)
                  : Uri.https(urlString);
              final selection = controller.selection;
              final link = '[$selectedText]($url)';
              controller.value = TextEditingValue(
                text: controller.text.replaceRange(
                  selection.start,
                  selection.end,
                  link,
                ),
                selection: TextSelection.collapsed(
                  offset: selection.start + link.length,
                ),
              );
              ContextMenuController.removeAny();
            },
          ),
        if (showFormatting) ...[
          ContextMenuButtonItem(
            label: l10n.checkList,
            onPressed: () {
              final text = controller.text;
              final selection = controller.selection;

              var start = selection.textBefore(text).lastIndexOf('\n');
              if (start == -1) start = 0;
              final end = selection.end;

              final fullLineSelection = TextSelection(
                baseOffset: start,
                extentOffset: end,
              );

              const checkBox = '- [ ]';

              final replacedRange = fullLineSelection
                  .textInside(text)
                  .split('\n')
                  .map(
                    (line) => line.startsWith(checkBox) || line.isEmpty
                        ? line
                        : '$checkBox $line',
                  )
                  .join('\n');
              controller.value = TextEditingValue(
                text: text.replaceRange(start, end, replacedRange),
                selection: TextSelection.collapsed(
                  offset: start + replacedRange.length,
                ),
              );
              ContextMenuController.removeAny();
            },
          ),
          ContextMenuButtonItem(
            label: l10n.quoteText,
            onPressed: () {
              final selection = value.selection;
              if (selectedText.isNotEmpty || !selection.isValid) {
                return wrap('>> ', '');
              }
              final lineStart = selection.start == 0
                  ? 0
                  : value.text.lastIndexOf('\n', selection.start - 1) + 1;
              controller.value = TextEditingValue(
                text: value.text.replaceRange(lineStart, lineStart, '>> '),
                selection: TextSelection.collapsed(offset: selection.start + 3),
              );
              ContextMenuController.removeAny();
            },
          ),
          ContextMenuButtonItem(
            label: l10n.spoilerText,
            onPressed: () => wrap('||'),
          ),
          ContextMenuButtonItem(
            label: l10n.boldText,
            onPressed: () => wrap('**'),
          ),
          ContextMenuButtonItem(
            label: l10n.italicText,
            onPressed: () => wrap('__'),
          ),
          ContextMenuButtonItem(
            label: l10n.strikeThrough,
            onPressed: () => wrap('~~'),
          ),
        ],
      ],
    );
  }
}
