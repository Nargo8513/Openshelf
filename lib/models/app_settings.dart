import 'package:flutter/material.dart';
import '../theme/app_palette.dart';

enum BookSearchServer {
  openLibrary,
  googleBooks,
  inventaire,
}

/// Global application settings persisted in shared preferences.
class AppSettings {
  final ThemeMode themeMode;
  final Locale? locale;
  final Color seedColor;
  final String? coversPath;
  final String? dbPath;
  final List<BookSearchServer> searchServers;
  final List<BookSearchServer> disabledSearchServers;
  final String? googleBooksApiKey;
  final String? bggToken;
  final int libraryGridColumns;
  final bool autoNoCoverShelf;
  final bool compressImages;
  final bool dynamicIconEnabled;
  final String? activeIconName;
  final bool hasSeenOnboarding;
  final bool pruneOrphanCategories;
  final List<int> excludedCategoriesFromPruning;

  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.locale,
    this.seedColor = AppPalette.defaultColor,
    this.coversPath,
    this.dbPath,
    this.searchServers = const [
      BookSearchServer.googleBooks,
      BookSearchServer.openLibrary,
      BookSearchServer.inventaire,
    ],
    this.disabledSearchServers = const [],
    this.googleBooksApiKey,
    this.bggToken,
    this.libraryGridColumns = 3,
    this.autoNoCoverShelf = true,
    this.compressImages = true,
    this.dynamicIconEnabled = false,
    this.activeIconName,
    this.hasSeenOnboarding = false,
    this.pruneOrphanCategories = true,
    this.excludedCategoriesFromPruning = const [],
  });

  AppSettings copyWith({
    ThemeMode? themeMode,
    Locale? locale,
    bool clearLocale = false,
    Color? seedColor,
    String? coversPath,
    String? dbPath,
    List<BookSearchServer>? searchServers,
    List<BookSearchServer>? disabledSearchServers,
    String? googleBooksApiKey,
    bool clearGoogleBooksApiKey = false,
    String? bggToken,
    bool clearBggToken = false,
    int? libraryGridColumns,
    bool? autoNoCoverShelf,
    bool? compressImages,
    bool? dynamicIconEnabled,
    String? activeIconName,
    bool clearActiveIconName = false,
    bool? hasSeenOnboarding,
    bool? pruneOrphanCategories,
    List<int>? excludedCategoriesFromPruning,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      locale: clearLocale ? null : (locale ?? this.locale),
      seedColor: seedColor ?? this.seedColor,
      coversPath: coversPath ?? this.coversPath,
      dbPath: dbPath ?? this.dbPath,
      searchServers: searchServers ?? this.searchServers,
      disabledSearchServers: disabledSearchServers ?? this.disabledSearchServers,
      googleBooksApiKey: clearGoogleBooksApiKey ? null : (googleBooksApiKey ?? this.googleBooksApiKey),
      bggToken: clearBggToken ? null : (bggToken ?? this.bggToken),
      libraryGridColumns: libraryGridColumns ?? this.libraryGridColumns,
      autoNoCoverShelf: autoNoCoverShelf ?? this.autoNoCoverShelf,
      compressImages: compressImages ?? this.compressImages,
      dynamicIconEnabled: dynamicIconEnabled ?? this.dynamicIconEnabled,
      activeIconName: clearActiveIconName ? null : (activeIconName ?? this.activeIconName),
      hasSeenOnboarding: hasSeenOnboarding ?? this.hasSeenOnboarding,
      pruneOrphanCategories: pruneOrphanCategories ?? this.pruneOrphanCategories,
      excludedCategoriesFromPruning: excludedCategoriesFromPruning ?? this.excludedCategoriesFromPruning,
    );
  }
}
