import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:git_desktop/src/presentation/presentation.dart';

/// 中文：读取图标字体唯一的 cmap 区段，返回首末码位。
/// English: Reads the icon font's single cmap segment as first and last code.
(int, int) _fontCodePoints(ByteData font) {
  for (var table = 0; table < font.getUint16(4); table++) {
    final record = 12 + table * 16;
    if (font.getUint32(record) != 0x636D6170) continue;
    final subtable = font.getUint32(record + 8) + 12;
    return (font.getUint16(subtable + 20), font.getUint16(subtable + 14));
  }
  throw StateError('cmap table is missing');
}

void main() {
  test('bundled icon font covers exactly the generated constants', () {
    final source = File(
      'lib/src/presentation/design_icons.dart',
    ).readAsStringSync();
    final codes = [
      for (final match in RegExp(r'\b0x([0-9a-f]{4})\b').allMatches(source))
        int.parse(match[1]!, radix: 16),
    ];
    final font = File('fonts/GitDesktopIcons.ttf').readAsBytesSync();
    final (first, last) = _fontCodePoints(ByteData.sublistView(font));

    expect(codes, [for (var code = first; code <= last; code++) code]);
  });

  test('interface code uses the shared icon set', () {
    final materialIcon = RegExp(r'\bIcons\.');
    final offenders = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File &&
            file.path.endsWith('.dart') &&
            materialIcon.hasMatch(file.readAsStringSync()))
          file.path,
    ];

    expect(offenders, isEmpty);
  });

  testWidgets('every idle toolbar action has its own icon', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: RepositoryOverviewViewData.ready(
            const RepositoryViewData(
              name: 'example',
              path: '/tmp/example',
              currentBranch: 'main',
            ),
          ),
        ),
      ),
    );

    IconData iconOf(RepositoryAction action) => tester
        .widget<Icon>(
          find.descendant(
            of: find.byKey(
              ValueKey<String>('repository-action-${action.name}'),
            ),
            matching: find.byType(Icon),
          ),
        )
        .icon!;
    final icons = [
      for (final action in const [
        RepositoryAction.commit,
        RepositoryAction.stash,
        RepositoryAction.pull,
        RepositoryAction.push,
        RepositoryAction.fetch,
        RepositoryAction.createBranch,
        RepositoryAction.mergeBranch,
        RepositoryAction.refresh,
        RepositoryAction.openRepository,
      ])
        iconOf(action),
    ];

    expect(icons.toSet(), hasLength(icons.length));
    expect(iconOf(RepositoryAction.fetch), GitDesktopIcons.fetch);
    expect(iconOf(RepositoryAction.refresh), GitDesktopIcons.refresh);
  });

  testWidgets('toolbar count stays clear of the icon center', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: RepositoryOverview(
          data: RepositoryOverviewViewData.ready(
            const RepositoryViewData(
              name: 'example',
              path: '/tmp/example',
              currentBranch: 'main',
              ahead: 2,
            ),
          ),
        ),
      ),
    );

    final push = find.byKey(const ValueKey<String>('repository-action-push'));
    final icon = tester.getRect(
      find.descendant(of: push, matching: find.byType(Icon)),
    );
    final count = tester.getRect(
      find.descendant(of: push, matching: find.text('2')),
    );
    expect(count.left, greaterThan(icon.center.dx + icon.width / 4));
  });
}
