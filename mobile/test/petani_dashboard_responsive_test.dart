import 'package:epupuk_mobile/models/user_model.dart';
import 'package:epupuk_mobile/screens/petani/petani_dashboard_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final user = UserModel(
    id: 1,
    username: 'petani_budi',
    nama: 'Budi Santoso',
    role: 'PETANI',
  );

  testWidgets(
      'beranda petani keeps quick-action labels readable on narrow phones',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(home: PetaniDashboardScreen(user: user, loadData: false)),
    );
    await tester.pump();

    expect(find.text('Ajukan\nSubsidi'), findsOneWidget);
    expect(find.text('Scan QR\nPupuk'), findsOneWidget);
    expect(find.text('Detail\nKuota'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
