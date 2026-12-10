import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:git_desktop/src/app/git_desktop_theme.dart';
import 'package:git_desktop/src/app/theme_preferences.dart';
import 'package:git_desktop/src/presentation/design_tokens.dart';

void main() {
  test('file store round-trips display mode selections', () async {
    final directory = await Directory.systemTemp.createTemp('git-theme-');
    addTearDown(() => directory.delete(recursive: true));
    final store = FileGitDesktopThemePreferencesStore(
      file: File('${directory.path}/ui-preferences.json'),
    );
    for (final mode in ThemeMode.values) {
      final expected = GitDesktopThemePreferences(mode: mode);
      await store.save(expected);
      expect(await store.load(), expected);
    }
  });

  test('file store publishes changes to other application windows', () async {
    final directory = await Directory.systemTemp.createTemp('git-theme-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/ui-preferences.json');
    final firstWindow = FileGitDesktopThemePreferencesStore(file: file);
    final secondWindow = FileGitDesktopThemePreferencesStore(file: file);
    await file.parent.create(recursive: true);
    final observed = firstWindow.watch().first;
    const expected = GitDesktopThemePreferences(mode: ThemeMode.dark);

    await secondWindow.save(expected);

    expect(await observed.timeout(const Duration(seconds: 2)), expected);
  });

  test('legacy color preset is ignored while preserving display mode', () {
    expect(
      GitDesktopThemePreferences.fromJson(<String, Object>{
        'themeMode': 'dark',
        'colorPreset': 'obsidian',
      }),
      const GitDesktopThemePreferences(mode: ThemeMode.dark),
    );
  });

  test('controller flush waits for queued theme persistence', () async {
    final store = _DelayedThemePreferencesStore();
    final container = ProviderContainer(
      overrides: [
        gitDesktopThemePreferencesStoreProvider.overrideWithValue(store),
      ],
    );
    addTearDown(container.dispose);
    final controller = container.read(
      gitDesktopThemePreferencesProvider.notifier,
    );

    controller.setThemeMode(ThemeMode.dark);
    var didFlush = false;
    final flush = controller.flushPendingWrites().then((_) => didFlush = true);
    await Future<void>.delayed(Duration.zero);
    expect(didFlush, isFalse);

    store.release();
    await flush;
    expect(store.saved, const GitDesktopThemePreferences(mode: ThemeMode.dark));
  });

  test('controller shutdown waits for the theme watcher to cancel', () async {
    final store = _DelayedWatchableThemePreferencesStore();
    final container = ProviderContainer(
      overrides: [
        gitDesktopThemePreferencesStoreProvider.overrideWithValue(store),
      ],
    );
    addTearDown(container.dispose);
    final controller = container.read(
      gitDesktopThemePreferencesProvider.notifier,
    );

    var didFinish = false;
    final shutdown = controller.prepareForShutdown().then(
      (_) => didFinish = true,
    );
    await store.cancellationStarted.future;
    expect(didFinish, isFalse);

    store.releaseCancellation();
    await shutdown;
    expect(didFinish, isTrue);
  });

  test('workbench theme maps the design system tokens', () {
    for (final brightness in Brightness.values) {
      final theme = buildGitDesktopTheme(brightness);
      final tokens = brightness == Brightness.dark
          ? GitDesktopColors.dark
          : GitDesktopColors.light;

      expect(theme.extension<GitDesktopColors>(), same(tokens));
      expect(theme.colorScheme.surface, tokens.bgApp);
      expect(theme.colorScheme.surfaceContainerLowest, tokens.bgPanel);
      expect(theme.colorScheme.surfaceContainerHigh, tokens.bgHover);
      expect(theme.hoverColor, tokens.bgHover);
      for (final surface in [
        tokens.bgPanel,
        tokens.bgRaised,
        tokens.bgToolbar,
        tokens.bgSelectedMuted,
      ]) {
        for (final (foreground, minimum) in [
          (tokens.textSubtle, 4.5),
          (tokens.accentRing, 3.0),
        ]) {
          final a = foreground.computeLuminance();
          final b = surface.computeLuminance();
          final ratio = a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
          expect(
            ratio,
            greaterThanOrEqualTo(minimum),
            reason: '$brightness: $foreground on $surface',
          );
        }
      }
      expect(theme.colorScheme.primary, tokens.accent);
      expect(theme.colorScheme.onPrimary, tokens.textOnAccent);
      expect(theme.colorScheme.outlineVariant, tokens.border);
      expect(theme.textTheme.bodyMedium?.fontSize, 13);
      expect(theme.textTheme.bodySmall?.fontSize, 12);
      expect(theme.textTheme.titleLarge?.fontSize, 15);
      final border = theme.inputDecorationTheme.border! as OutlineInputBorder;
      expect(border.borderRadius, BorderRadius.circular(GitDesktopRadius.sm));
    }
    expect(GitDesktopColors.light.lanes, hasLength(8));
    expect(GitDesktopColors.dark.accent, const Color(0xFF2CC4E0));
  });

  test(
    'Git counts meet 4.5:1 contrast for focused and unfocused file rows',
    () {
      for (final tokens in [GitDesktopColors.light, GitDesktopColors.dark]) {
        for (final background in [
          tokens.bgPanel,
          tokens.bgSelected,
          tokens.bgSelectedMuted,
        ]) {
          for (final foreground in [tokens.gitAdded, tokens.gitDeleted]) {
            final a = foreground.computeLuminance();
            final b = background.computeLuminance();
            expect(
              (a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05)),
              greaterThanOrEqualTo(4.5),
              reason: '$foreground on $background',
            );
          }
        }
      }
    },
  );
}

final class _DelayedThemePreferencesStore
    implements GitDesktopThemePreferencesStore {
  final Completer<void> _release = Completer<void>();
  GitDesktopThemePreferences? saved;

  void release() => _release.complete();

  @override
  Future<GitDesktopThemePreferences> load() async =>
      GitDesktopThemePreferences.defaults;

  @override
  Future<void> save(GitDesktopThemePreferences preferences) async {
    await _release.future;
    saved = preferences;
  }
}

final class _DelayedWatchableThemePreferencesStore
    implements WatchableGitDesktopThemePreferencesStore {
  _DelayedWatchableThemePreferencesStore() {
    _controller = StreamController<GitDesktopThemePreferences>(
      onCancel: () async {
        if (!cancellationStarted.isCompleted) cancellationStarted.complete();
        await _cancellationRelease.future;
      },
    );
  }

  late final StreamController<GitDesktopThemePreferences> _controller;
  final Completer<void> cancellationStarted = Completer<void>();
  final Completer<void> _cancellationRelease = Completer<void>();

  void releaseCancellation() => _cancellationRelease.complete();

  @override
  Future<GitDesktopThemePreferences> load() async =>
      GitDesktopThemePreferences.defaults;

  @override
  Future<void> save(GitDesktopThemePreferences preferences) async {}

  @override
  Stream<GitDesktopThemePreferences> watch() => _controller.stream;
}
