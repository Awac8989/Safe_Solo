import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:safesolo/core/providers/app_provider.dart';
import 'package:safesolo/views/watch/smartwatch_connection_page.dart';

void main() {
  testWidgets('SmartwatchConnectionPage renders device telemetry and controls', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AppProvider(),
        child: const MaterialApp(
          home: SmartwatchConnectionPage(),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // Verify Redesigned Watch Companion Title and Clean 3 Tabs
    expect(find.text('Galaxy Watch 5 & Sức khỏe'), findsOneWidget);
    expect(find.text('Bước & Sinh tồn'), findsOneWidget);
    expect(find.text('Té ngã & Đột quỵ'), findsOneWidget);
    expect(find.text('Kết nối & Cảm biến'), findsOneWidget);
    expect(find.text('Chưa ghép nối'), findsOneWidget);
  });
}
