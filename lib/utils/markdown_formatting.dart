import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/widgets/adaptive_dialogs/show_text_input_dialog.dart';
import 'package:material_ui/material_ui.dart';

TextSelection _selection(TextEditingValue value) => value.selection.isValid
    ? value.selection
    : TextSelection.collapsed(offset: value.text.length);

void _replace(
  TextEditingController controller,
  int start,
  int end,
  String text,
  int cursor,
) {
  controller.value = TextEditingValue(
    text: controller.text.replaceRange(start, end, text),
    selection: TextSelection.collapsed(offset: cursor),
  );
}

void wrapMarkdown(
  TextEditingController controller,
  String before, [
  String? after,
]) {
  after ??= before;
  final selection = _selection(controller.value);
  final selected = selection.textInside(controller.text);
  _replace(
    controller,
    selection.start,
    selection.end,
    '$before$selected$after',
    selected.isEmpty
        ? selection.start + before.length
        : selection.start + before.length + selected.length + after.length,
  );
}

void quoteMarkdown(TextEditingController controller) {
  final selection = _selection(controller.value);
  if (!selection.isCollapsed) return wrapMarkdown(controller, '>> ', '');
  final text = controller.text;
  final lineStart = selection.start == 0
      ? 0
      : text.lastIndexOf('\n', selection.start - 1) + 1;
  _replace(controller, lineStart, lineStart, '>> ', selection.start + 3);
}

void checklistMarkdown(TextEditingController controller) {
  final text = controller.text;
  final selection = _selection(controller.value);
  var start = selection.textBefore(text).lastIndexOf('\n');
  if (start == -1) start = 0;
  const checkBox = '- [ ]';
  final replaced = text
      .substring(start, selection.end)
      .split('\n')
      .map(
        (line) => line.startsWith(checkBox) || line.isEmpty
            ? line
            : '$checkBox $line',
      )
      .join('\n');
  _replace(controller, start, selection.end, replaced, start + replaced.length);
}

void linkMarkdown(TextEditingController controller, Uri url) {
  final selection = _selection(controller.value);
  final selected = selection.textInside(controller.text);
  final link = selected.isEmpty ? '$url' : '[$selected]($url)';
  _replace(
    controller,
    selection.start,
    selection.end,
    link,
    selection.start + link.length,
  );
}

Future<Uri?> askMarkdownLink(BuildContext context) async {
  final l10n = L10n.of(context);
  final input = await showTextInputDialog(
    context: context,
    title: l10n.addLink,
    okLabel: l10n.ok,
    cancelLabel: l10n.cancel,
    validator: (text) {
      if (text.isEmpty) return l10n.pleaseFillOut;
      try {
        text.startsWith('http') ? Uri.parse(text) : Uri.https(text);
      } catch (_) {
        return l10n.invalidUrl;
      }
      return null;
    },
    hintText: 'www...',
    keyboardType: TextInputType.url,
    autofocusField: true,
  );
  if (input == null) return null;
  return input.startsWith('http') ? Uri.parse(input) : Uri.https(input);
}
