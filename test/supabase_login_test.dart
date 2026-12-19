import 'package:compose/pages/supabase_login/supabase_login_page.dart';
import 'package:compose/widgets/supabase_gate.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('login page validates empty fields and hides offline option', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: SupabaseLoginPage(onContinueOffline: () {})),
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();
    expect(find.text('Enter your email and password.'), findsOneWidget);
    expect(find.text('Continue to chat without sign in'), findsNothing);
  });

  testWidgets(
    'gate passes the app through when the backend is not configured',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: SupabaseGate(child: Text('chat'))),
      );
      expect(find.text('chat'), findsOneWidget);
    },
  );
}
