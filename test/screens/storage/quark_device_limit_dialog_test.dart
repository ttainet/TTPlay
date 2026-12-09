import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ttplay/screens/storage/mount_form_widgets.dart';
import 'package:ttplay/screens/storage/quark_device_limit_dialog.dart';

void main() {
  group('showQuarkDeviceLimitDialog', () {
    testWidgets('renders explanation, resolution steps, and raw detail without switch button by default', (
      tester,
    ) async {
      bool? dialogResult;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  dialogResult = await showQuarkDeviceLimitDialog(
                    context,
                    rawDetail: 'Quark: device limit [{0}] [/file/sort, page 1, HTTP 400, code 32009]',
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('夸克 PC 端设备数已达上限'), findsOneWidget);
      expect(find.text('为什么会报错？'), findsOneWidget);
      expect(find.text('如何解决？'), findsOneWidget);
      expect(
        find.textContaining('原始报错：Quark: device limit [{0}] [/file/sort, page 1, HTTP 400, code 32009]'),
        findsOneWidget,
      );
      expect(find.text('改用飞牛 FN 授权'), findsNothing);
      expect(find.text('我知道了'), findsOneWidget);

      await tester.tap(find.text('我知道了'));
      await tester.pumpAndSettle();
      expect(dialogResult, isFalse);
    });

    testWidgets('returns true when user chooses to switch to Feiniu FN OAuth', (tester) async {
      bool? dialogResult;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  dialogResult = await showQuarkDeviceLimitDialog(context, allowSwitchToFn: true);
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('我知道了'), findsOneWidget);
      expect(find.text('改用飞牛 FN 授权'), findsOneWidget);

      await tester.tap(find.text('改用飞牛 FN 授权'));
      await tester.pumpAndSettle();
      expect(dialogResult, isTrue);
    });
  });

  group('MountErrorBanner', () {
    testWidgets('renders optional action button and invokes callback', (tester) async {
      var tapped = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MountErrorBanner(
              message: '夸克 PC 客户端设备数已达上限（code 32009）',
              actionLabel: '查看原因',
              onAction: () => tapped++,
            ),
          ),
        ),
      );

      expect(find.text('夸克 PC 客户端设备数已达上限（code 32009）'), findsOneWidget);
      expect(find.text('查看原因'), findsOneWidget);

      await tester.tap(find.text('查看原因'));
      expect(tapped, 1);
    });
  });
}
