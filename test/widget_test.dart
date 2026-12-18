import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sport_and_life/main.dart';

void main() {
  testWidgets('SportAndLifeApp smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const SportAndLifeApp());
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(MaterialApp), findsOneWidget);
  });
}
