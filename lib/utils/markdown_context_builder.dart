// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/utils/markdown_formatting.dart';
import 'package:hermes/utils/platform_infos.dart';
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

    void apply(void Function(TextEditingController) format) {
      format(controller);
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
              final url = await askMarkdownLink(context);
              if (url == null) return;
              apply((controller) => linkMarkdown(controller, url));
            },
          ),
        if (showFormatting) ...[
          ContextMenuButtonItem(
            label: l10n.checkList,
            onPressed: () => apply(checklistMarkdown),
          ),
          ContextMenuButtonItem(
            label: l10n.quoteText,
            onPressed: () => apply(quoteMarkdown),
          ),
          ContextMenuButtonItem(
            label: l10n.spoilerText,
            onPressed: () => apply((c) => wrapMarkdown(c, '||')),
          ),
          ContextMenuButtonItem(
            label: l10n.boldText,
            onPressed: () => apply((c) => wrapMarkdown(c, '**')),
          ),
          ContextMenuButtonItem(
            label: l10n.italicText,
            onPressed: () => apply((c) => wrapMarkdown(c, '__')),
          ),
          ContextMenuButtonItem(
            label: l10n.strikeThrough,
            onPressed: () => apply((c) => wrapMarkdown(c, '~~')),
          ),
        ],
      ],
    );
  }
}
