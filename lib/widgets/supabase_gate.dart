import 'package:compose/pages/supabase_login/supabase_login_page.dart';
import 'package:compose/utils/supabase_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Shows the Supabase sign in until the user has a session, then [child].
/// Does nothing when the backend is not configured.
class SupabaseGate extends StatefulWidget {
  final Widget child;
  const SupabaseGate({super.key, required this.child});

  @override
  State<SupabaseGate> createState() => _SupabaseGateState();
}

class _SupabaseGateState extends State<SupabaseGate> {
  /// Set when the user skipped sign in after a connection error. Lasts for
  /// this app run only.
  bool _skipped = false;

  @override
  Widget build(BuildContext context) {
    if (!SupabaseService.loginRequired || _skipped) return widget.child;
    return StreamBuilder<AuthState>(
      stream: SupabaseService.client.auth.onAuthStateChange,
      builder: (context, _) => SupabaseService.isSignedIn
          ? widget.child
          : SupabaseLoginPage(
              onContinueOffline: () => setState(() => _skipped = true),
            ),
    );
  }
}
