import 'package:matrix/matrix.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Super Chat backend (Supabase). Configure at build time:
///   --dart-define=SUPABASE_URL=http://LAPTOP_IP:54321
///   --dart-define=SUPABASE_ANON_KEY=PUBLISHABLE_KEY
class SupabaseService {
  static const url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'http://192.168.1.36:54321',
  );
  static const anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  static bool _ready = false;
  static bool get isReady => _ready;

  static SupabaseClient get client => Supabase.instance.client;

  /// Never blocks app startup: chat must work even if Supabase is down.
  static Future<void> init() async {
    if (anonKey.isEmpty) {
      Logs().w('[Supabase] SUPABASE_ANON_KEY not set, backend disabled');
      return;
    }
    try {
      await Supabase.initialize(url: url, publishableKey: anonKey);
      _ready = true;
    } catch (e, s) {
      Logs().e('[Supabase] init failed', e, s);
    }
  }
}
