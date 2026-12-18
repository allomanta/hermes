import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/utils/backslash_command.dart';

void main() {
  const commands = ['me', 'shrug', 'html'];

  test('a known command after a backslash becomes a slash command', () {
    expect(backslashCommand(r'\me waves', commands), '/me waves');
    expect(backslashCommand(r'\shrug', commands), '/shrug');
    expect(backslashCommand(r'\ME waves', commands), '/ME waves');
    expect(backslashCommand('\\me\nsecond line', commands), '/me\nsecond line');
  });

  test('anything else is left as text', () {
    for (final text in [
      r'\o/',
      r'\frac{1}{2}',
      r'\unknown command',
      r'\mean it',
      r'say \me',
      '/me waves',
      r'\',
      '',
    ]) {
      expect(backslashCommand(text, commands), isNull, reason: text);
    }
  });
}
