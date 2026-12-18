final _backslashCommand = RegExp(r'^\\(\w+)(?=\s|$)');

String? backslashCommand(String text, Iterable<String> commands) {
  final command = _backslashCommand.firstMatch(text)?[1]?.toLowerCase();
  if (command == null || !commands.contains(command)) return null;
  return '/${text.substring(1)}';
}
