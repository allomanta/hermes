// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/utils/app_font.dart';

void main() {
  group('AppFont.parsePangoFamily', () {
    test('strips gsettings quotes and size', () {
      expect(AppFont.parsePangoFamily("'Noto Sans  10'\n"), 'Noto Sans');
      expect(AppFont.parsePangoFamily("'Cantarell 11'"), 'Cantarell');
    });

    test('strips style words but keeps the family', () {
      expect(AppFont.parsePangoFamily("'Noto Sans Bold 10'"), 'Noto Sans');
      expect(
        AppFont.parsePangoFamily("'Atkinson Hyperlegible Next Semi-Bold 10.5'"),
        'Atkinson Hyperlegible Next',
      );
      expect(AppFont.parsePangoFamily("'Black 10'"), 'Black');
    });

    test('takes the first of several families', () {
      expect(AppFont.parsePangoFamily("'Noto Sans, 10'"), 'Noto Sans');
      expect(AppFont.parsePangoFamily("'Inter,Noto Sans 10'"), 'Inter');
    });

    test('returns null for nothing', () {
      expect(AppFont.parsePangoFamily(null), isNull);
      expect(AppFont.parsePangoFamily("''"), isNull);
    });
  });
}
