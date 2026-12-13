import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/utils/markdown_formatting.dart';
import 'package:material_ui/material_ui.dart';

TextEditingController _text(String text, TextSelection selection) =>
    TextEditingController(text: text)..selection = selection;

void main() {
  test('wrapping puts the cursor inside or after the markers', () {
    final empty = _text('hi ', const TextSelection.collapsed(offset: 3));
    wrapMarkdown(empty, '**');
    expect(empty.text, 'hi ****');
    expect(empty.selection.baseOffset, 5);

    final selected = _text(
      'hi there',
      const TextSelection(baseOffset: 3, extentOffset: 8),
    );
    wrapMarkdown(selected, '||');
    expect(selected.text, 'hi ||there||');
    expect(selected.selection.baseOffset, 12);
  });

  test('without a cursor the text is formatted at the end', () {
    final controller = TextEditingController(text: 'hi');
    wrapMarkdown(controller, '`');
    expect(controller.text, 'hi``');
  });

  test('quotes and checklists work on lines', () {
    final quote = _text('one\ntwo', const TextSelection.collapsed(offset: 6));
    quoteMarkdown(quote);
    expect(quote.text, 'one\n>> two');

    final list = _text(
      'one\ntwo',
      const TextSelection(baseOffset: 0, extentOffset: 7),
    );
    checklistMarkdown(list);
    expect(list.text, '- [ ] one\n- [ ] two');
  });

  test('links wrap the selection or insert the address', () {
    final url = Uri.parse('https://example.org');
    final selected = _text(
      'see docs',
      const TextSelection(baseOffset: 4, extentOffset: 8),
    );
    linkMarkdown(selected, url);
    expect(selected.text, 'see [docs](https://example.org)');

    final empty = _text('see ', const TextSelection.collapsed(offset: 4));
    linkMarkdown(empty, url);
    expect(empty.text, 'see https://example.org');
  });
}
