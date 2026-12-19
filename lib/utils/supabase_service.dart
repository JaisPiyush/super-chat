import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:matrix/matrix.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// App roles stored in the `user_roles` table. `admin` implies every other role.
enum AppRole { qrManager, accountant, admin }

extension AppRoleExtension on AppRole {
  String get dbName => switch (this) {
    AppRole.qrManager => 'qr_manager',
    AppRole.accountant => 'accountant',
    AppRole.admin => 'admin',
  };
}

/// Super Chat backend (Supabase). Configure at build time:
///   --dart-define=SUPABASE_URL=http://LAPTOP_IP:54321
///   --dart-define=SUPABASE_ANON_KEY=PUBLISHABLE_KEY
///
/// Staff sign in to Supabase (email + password, one account per person) before
/// the Matrix login. Row level security decides what each account may do; the
/// roles loaded here only decide what the UI shows.
class SupabaseService {
  static const url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'http://192.168.1.36:54321',
  );
  static const anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  static bool _ready = false;
  static bool get isReady => _ready;

  /// Whether a Supabase login is required. False when the backend is not
  /// configured or failed to start, so chat keeps working without it.
  static bool get loginRequired => _ready;

  static SupabaseClient get client => Supabase.instance.client;

  static bool get isSignedIn => _ready && client.auth.currentSession != null;
  static String? get userId => _ready ? client.auth.currentUser?.id : null;

  /// Roles of the signed in user. Empty when signed out or not yet loaded.
  static final ValueNotifier<Set<String>> roles = ValueNotifier(const {});

  static bool hasRole(AppRole role) =>
      roles.value.contains(role.dbName) || roles.value.contains('admin');

  static StreamSubscription<AuthState>? _authSub;

  /// Never blocks app startup: chat must work even if Supabase is down.
  static Future<void> init() async {
    if (anonKey.isEmpty) {
      Logs().w('[Supabase] SUPABASE_ANON_KEY not set, backend disabled');
      return;
    }
    try {
      await Supabase.initialize(url: url, publishableKey: anonKey);
      _ready = true;
      _authSub = client.auth.onAuthStateChange.listen((state) {
        if (state.session == null) {
          roles.value = const {};
        } else if (state.event == AuthChangeEvent.signedIn ||
            state.event == AuthChangeEvent.initialSession) {
          unawaited(loadRoles());
        }
      });
      if (isSignedIn) unawaited(loadRoles());
    } catch (e, s) {
      Logs().e('[Supabase] init failed', e, s);
    }
  }

  static Future<void> signIn(String email, String password) async {
    await client.auth.signInWithPassword(email: email, password: password);
    await loadRoles();
  }

  static Future<void> signOut() async {
    if (!_ready) return;
    await client.auth.signOut();
    roles.value = const {};
  }

  /// Reads the signed in user's roles. Failures leave the previous roles in
  /// place (e.g. when offline) rather than hiding features.
  static Future<void> loadRoles() async {
    final id = userId;
    if (id == null) return;
    try {
      final rows = await client
          .from('user_roles')
          .select('role')
          .eq('user_id', id);
      roles.value = {for (final r in rows) r['role'] as String};
    } catch (e, s) {
      Logs().w('[Supabase] could not load roles', e, s);
    }
  }

  @visibleForTesting
  static Future<void> disposeForTest() async => _authSub?.cancel();
}
