// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hermes/config/setting_keys.dart';
import 'package:matrix/matrix_api_lite/utils/logs.dart';

/// Resolves the font families the app uses for normal and monospace text.
///
/// Flutter already uses the system font on Android, iOS, macOS and Windows,
/// but on Linux it asks for Roboto, so the desktop fonts have to be looked up.
///
/// Flutter on Linux also cannot find installed fonts by family name (it only
/// uses fontconfig for per-character fallback), so [loadFamilies] reads the
/// font files fontconfig lists and registers them with a [FontLoader].
abstract class AppFont {
  /// Used for monospace text unless the user picks something else.
  static const defaultMonospaceFamily = 'RobotoMono';

  static String? _systemFamily;
  static String? _systemMonospaceFamily;
  static Future<void>? _systemFamiliesLoading;
  static final Map<bool, Future<List<String>>> _installedFamilies = {};
  static final Map<String, Future<void>> _loadedFamilies = {};

  /// Whether the system fonts must be looked up instead of using Flutter's
  /// platform default.
  static bool get needsSystemLookup =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;

  /// The detected desktop font, once [loadSystemFamilies] has run.
  static String? get systemFamily => _systemFamily;

  /// The detected desktop monospace font, once [loadSystemFamilies] has run
  /// on Linux; elsewhere the platform's usual monospace font.
  static String? get systemMonospaceFamily => needsSystemLookup
      ? _systemMonospaceFamily
      : switch (defaultTargetPlatform) {
          _ when kIsWeb => null,
          TargetPlatform.android => 'monospace',
          TargetPlatform.iOS || TargetPlatform.macOS => 'Menlo',
          TargetPlatform.windows => 'Consolas',
          _ => null,
        };

  /// The family for [ThemeData.fontFamily]; null keeps the platform default.
  static String? get family {
    if (AppSettings.useSystemFont.value) return _systemFamily;
    return _nonEmpty(AppSettings.fontFamily.value);
  }

  /// The family for code, keys and other monospace text.
  static String get monospaceFamily {
    if (AppSettings.useSystemMonospaceFont.value) {
      return systemMonospaceFamily ?? defaultMonospaceFamily;
    }
    return _nonEmpty(AppSettings.monospaceFontFamily.value) ??
        defaultMonospaceFamily;
  }

  /// Looks up the system fonts if needed and registers the chosen text and
  /// monospace fonts, so they are ready before the theme uses them.
  static Future<void> loadFamilies() async {
    if (!needsSystemLookup) return;
    if (AppSettings.useSystemFont.value ||
        AppSettings.useSystemMonospaceFont.value) {
      await loadSystemFamilies();
    }
    await Future.wait([
      if (family case final family?) _loadFamily(family),
      _loadFamily(monospaceFamily),
    ]);
  }

  /// Registers the installed files of [family]; each family is read once.
  static Future<void> _loadFamily(String family) =>
      _loadedFamilies[family.toLowerCase()] ??= () async {
        final output = await _run('fc-list', ['--format=%{file}\n', family]);
        // Flutter reads TrueType and OpenType files, not bitmap or Type 1.
        final allFiles = {
          for (final line in (output ?? '').split('\n'))
            if (_nonEmpty(line) case final file?)
              if (_fontFileExtension.hasMatch(file)) file,
        };
        // Some families are installed both as static and as variable fonts;
        // mixing them confuses weight matching, so static files win.
        final staticFiles = allFiles.where((f) => !_isVariableFontFile(f));
        final files = staticFiles.isEmpty ? allFiles : staticFiles;
        if (files.isEmpty) {
          Logs().w('[AppFont] No font files found for $family');
          return;
        }
        final loader = FontLoader(family);
        for (final file in files) {
          loader.addFont(File(file).readAsBytes().then(ByteData.sublistView));
        }
        try {
          await loader.load();
          Logs().v('[AppFont] Loaded ${files.length} files for $family');
        } catch (e, s) {
          Logs().w('[AppFont] Unable to load $family', e, s);
        }
      }();

  static final _fontFileExtension = RegExp(
    r'\.(ttf|otf|ttc|otc)$',
    caseSensitive: false,
  );

  static bool _isVariableFontFile(String path) =>
      path.split('/').last.contains('[');

  /// Looks up the desktop fonts: the GTK interface and monospace fonts, else
  /// what fontconfig gives for sans-serif and monospace.
  static Future<void> loadSystemFamilies() {
    if (!needsSystemLookup) return Future.value();
    return _systemFamiliesLoading ??= () async {
      _systemFamily = await _lookUpSystemFamily('font-name', 'sans-serif');
      _systemMonospaceFamily = await _lookUpSystemFamily(
        'monospace-font-name',
        'monospace',
      );
      Logs().v(
        '[AppFont] System fonts: $_systemFamily, $_systemMonospaceFamily',
      );
    }();
  }

  static Future<String?> _lookUpSystemFamily(
    String gsettingsKey,
    String fontconfigAlias,
  ) async =>
      parsePangoFamily(
        await _run('gsettings', [
          'get',
          'org.gnome.desktop.interface',
          gsettingsKey,
        ]),
      ) ??
      _nonEmpty(
        await _run('fc-match', ['--format=%{family[0]}', fontconfigAlias]),
      );

  /// Font families installed on this system, sorted; empty where they cannot
  /// be listed. With [monospace], only fixed-width, non-colour fonts.
  static Future<List<String>> installedFamilies({bool monospace = false}) =>
      _installedFamilies[monospace] ??= () async {
        if (!needsSystemLookup) return const <String>[];
        final output = await _run('fc-list', [
          '--format=%{family[0]}\n',
          if (monospace) ':spacing=mono:color=false',
        ]);
        return <String>{
          for (final line in (output ?? '').split('\n'))
            if (_nonEmpty(line.replaceAll(r'\', '')) case final family?)
              if (!family.startsWith('.')) family,
        }.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      }();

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
