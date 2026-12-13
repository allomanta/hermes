// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hermes/config/setting_keys.dart';
import 'package:matrix/matrix_api_lite/utils/logs.dart';

/// Resolves the font family the app theme should use.
///
/// Flutter already uses the system font on Android, iOS, macOS and Windows,
/// but on Linux it asks for Roboto, so the desktop font has to be looked up.
abstract class AppFont {
  static String? _systemFamily;
  static bool _systemFamilyLoaded = false;
  static List<String>? _installedFamilies;

  /// Whether the system font must be looked up instead of using Flutter's
  /// platform default.
  static bool get needsSystemLookup =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;

  /// The detected desktop font, once [loadSystemFamily] has run.
  static String? get systemFamily => _systemFamily;

  /// The family for [ThemeData.fontFamily]; null keeps the platform default.
  static String? get family {
    if (AppSettings.useSystemFont.value) return _systemFamily;
    final custom = AppSettings.fontFamily.value.trim();
    return custom.isEmpty ? null : custom;
  }

  /// Looks up the desktop font: the GTK interface font, else what fontconfig
  /// gives for sans-serif.
  static Future<String?> loadSystemFamily() async {
    if (_systemFamilyLoaded || !needsSystemLookup) return _systemFamily;
    _systemFamilyLoaded = true;
    _systemFamily =
        parsePangoFamily(
          await _run('gsettings', [
            'get',
            'org.gnome.desktop.interface',
            'font-name',
          ]),
        ) ??
        _nonEmpty(
          await _run('fc-match', ['--format=%{family[0]}', 'sans-serif']),
        );
    Logs().v('[AppFont] System font: $_systemFamily');
    return _systemFamily;
  }

  /// Font families installed on this system, sorted; empty where they cannot
  /// be listed.
  static Future<List<String>> installedFamilies() async {
    final cached = _installedFamilies;
    if (cached != null) return cached;
    if (!needsSystemLookup) return _installedFamilies = const [];
    final output = await _run('fc-list', ['--format=%{family[0]}\n']);
    final families = <String>{
      for (final line in (output ?? '').split('\n'))
        if (_nonEmpty(line.replaceAll(r'\', '')) case final family?)
          if (!family.startsWith('.')) family,
    }.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return _installedFamilies = families;
  }

  static const _pangoStyleWords = {
    'regular',
    'normal',
    'book',
    'roman',
    'italic',
    'oblique',
    'thin',
    'hairline',
    'light',
    'medium',
    'bold',
    'heavy',
    'black',
    'condensed',
    'expanded',
    'semi-bold',
    'semibold',
    'demi-bold',
    'ultra-light',
    'extra-light',
    'semi-light',
    'ultra-bold',
    'extra-bold',
    'ultra-heavy',
    'small-caps',
  };

  /// Takes the family out of a Pango font description such as
  /// `'Noto Sans Bold 10'` or `'Cantarell, 11'`.
  @visibleForTesting
  static String? parsePangoFamily(String? description) {
    if (description == null) return null;
    var text = description.trim();
    if (text.length >= 2 && text.startsWith("'") && text.endsWith("'")) {
      text = text.substring(1, text.length - 1);
    }
    final words = text.split(RegExp(r'\s+'))..removeWhere((w) => w.isEmpty);
    if (words.isNotEmpty &&
        RegExp(r'^\d+(\.\d+)?(px)?$').hasMatch(words.last)) {
      words.removeLast();
    }
    while (words.length > 1 &&
        _pangoStyleWords.contains(words.last.toLowerCase())) {
      words.removeLast();
    }
    // A description may list several families; the first one is used.
    return _nonEmpty(words.join(' ').split(',').first);
  }

  static String? _nonEmpty(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static Future<String?> _run(String executable, List<String> args) async {
    try {
      final result = await Process.run(executable, args);
      if (result.exitCode != 0) return null;
      return result.stdout as String;
    } catch (e) {
      Logs().v('[AppFont] Unable to run $executable', e);
      return null;
    }
  }
}
