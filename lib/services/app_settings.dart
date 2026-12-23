import 'package:material_ui/material_ui.dart';

import '../l10n/app_locales.dart';
import '../models/group.dart';
import 'settings_service.dart';

/// Device-wide preferences shared by the app root and settings route.
class AppSettings extends ChangeNotifier {
  AppSettings._(this._service, this._themeMode, this._locale, this._fullCurrencySymbols);

  final SettingsService _service;
  ThemeMode _themeMode;
  Locale? _locale;
  bool _fullCurrencySymbols;
  bool _saving = false;

  ThemeMode get themeMode => _themeMode;

  /// The language override chosen in App settings (issue #51); null means
  /// "System default" -- follow the device locale.
  Locale? get locale => _locale;

  /// Whether amounts show full currency symbols (CN¥, CA\$) rather
  /// than short ones (¥, \$) (#347).
  bool get fullCurrencySymbols => _fullCurrencySymbols;

  bool get saving => _saving;

  static Future<AppSettings> load(SettingsService service) async =>
      AppSettings._(
        service,
        await service.themeMode(),
        localeFromTag(await service.preferredLocaleTag()),
        await service.fullCurrencySymbols(),
      );

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_saving || mode == _themeMode) return;
    final previous = _themeMode;
    _themeMode = mode;
    _saving = true;
    notifyListeners();
    try {
      await _service.setThemeMode(mode);
    } catch (_) {
      _themeMode = previous;
      rethrow;
    } finally {
      _saving = false;
      notifyListeners();
    }
  }

  /// Switches the app's language to [locale], or back to following the
  /// device when null. Applies immediately (listeners are notified before
  /// the write finishes, so the UI updates without waiting on disk), and
  /// reverts and rethrows if persisting fails -- same contract as
  /// [setThemeMode].
  Future<void> setLocale(Locale? locale) async {
    if (_saving || locale == _locale) return;
    final previous = _locale;
    _locale = locale;
    _saving = true;
    notifyListeners();
    try {
      await _service.setPreferredLocaleTag(tagFromLocale(locale));
    } catch (_) {
      _locale = previous;
      rethrow;
    } finally {
      _saving = false;
      notifyListeners();
    }
  }

  /// Switches full currency symbols on or off (#347), with the same
  /// contract as [setThemeMode].
  Future<void> setFullCurrencySymbols(bool value) async {
    if (_saving || value == _fullCurrencySymbols) return;
    _fullCurrencySymbols = value;
    _saving = true;
    notifyListeners();
    try {
      await _service.setFullCurrencySymbols(value);
    } catch (_) {
      _fullCurrencySymbols = !value;
      rethrow;
    } finally {
      _saving = false;
      notifyListeners();
    }
  }
}

class AppSettingsScope extends InheritedNotifier<AppSettings> {
  const AppSettingsScope(
      {super.key, required super.notifier, required super.child});

  static AppSettings of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppSettingsScope>()!.notifier!;

  /// [of], or null where there's no scope (a test pumping one screen).
  static AppSettings? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppSettingsScope>()?.notifier;
}

/// The symbol [group]'s amounts show here (#347): short unless Full
/// currency symbols is on. Rebuilds the caller when the setting changes.
extension GroupSymbol on BuildContext {
  bool get fullCurrencySymbols => AppSettingsScope.maybeOf(this)?.fullCurrencySymbols ?? false;

  String symbolOf(Group group) => group.symbol(full: fullCurrencySymbols);
}
