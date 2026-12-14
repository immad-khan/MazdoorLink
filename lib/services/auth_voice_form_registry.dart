import 'package:flutter/widgets.dart';

/// Exposes the active sign-in/sign-up form to the app-wide microphone button
/// without coupling the global overlay to the authentication screen internals.
class AuthVoiceFormRegistry {
  AuthVoiceFormRegistry._();

  static Object? _owner;
  static WidgetBuilder? _sheetBuilder;
  static bool Function()? _canOpen;

  static WidgetBuilder? get activeSheetBuilder {
    if (_sheetBuilder == null || !(_canOpen?.call() ?? false)) return null;
    return _sheetBuilder;
  }

  static void register({
    required Object owner,
    required WidgetBuilder sheetBuilder,
    required bool Function() canOpen,
  }) {
    _owner = owner;
    _sheetBuilder = sheetBuilder;
    _canOpen = canOpen;
  }

  static void unregister(Object owner) {
    if (!identical(_owner, owner)) return;
    _owner = null;
    _sheetBuilder = null;
    _canOpen = null;
  }
}
