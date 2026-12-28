import 'package:familyline/widgets/keyboard_closer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _show(WidgetTester tester, List<Widget> children) async {
  await tester.pumpWidget(MaterialApp(
    builder: (_, child) => KeyboardCloser(child: child!),
    home: Scaffold(body: Column(children: children)),
  ));
}

/// Focuses the field and slides the keyboard up under it.
Future<void> _openKeyboard(WidgetTester tester, Finder field) async {
  await tester.tap(field);
  tester.view.viewInsets = const FakeViewPadding(bottom: 900);
  addTearDown(tester.view.reset);
  await tester.pump();
  await tester.pump();
}

void main() {
  for (final type in [TextInputType.phone, TextInputType.number]) {
    testWidgets('${type.toJson()['name']} has a Done button that closes it', (tester) async {
      await _show(tester, [TextField(keyboardType: type)]);
      await _openKeyboard(tester, find.byType(TextField));
      expect(tester.testTextInput.isVisible, isTrue);

      // It sits right on top of the keyboard, not behind it.
      expect(tester.getBottomLeft(find.text('Done')).dy, lessThanOrEqualTo(300));
      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump();
      expect(tester.testTextInput.isVisible, isFalse);
      expect(find.text('Done'), findsNothing);
    });
  }

  testWidgets('a long text gets Done, a field with its own closing key does not',
      (tester) async {
    await _show(tester, const [
      TextField(key: Key('story'), maxLines: 3),
      TextField(key: Key('name')),
      TextField(key: Key('chat'), maxLines: 3, textInputAction: TextInputAction.send),
    ]);
    await _openKeyboard(tester, find.byKey(const Key('story')));
    expect(find.text('Done'), findsOneWidget);
    await _openKeyboard(tester, find.byKey(const Key('name')));
    expect(find.text('Done'), findsNothing);
    await _openKeyboard(tester, find.byKey(const Key('chat')));
    expect(find.text('Done'), findsNothing);
  });

  testWidgets('tapping an empty part closes it, tapping a button does not', (tester) async {
    var sent = 0;
    await _show(tester, [
      const TextField(),
      TextButton(onPressed: () => sent++, child: const Text('Send')),
      const SizedBox(height: 60, child: Text('empty')),
    ]);
    await _openKeyboard(tester, find.byType(TextField));
    await tester.tap(find.text('Send'));
    await tester.pump();
    expect(sent, 1);
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.tap(find.text('empty'));
    await tester.pump();
    expect(tester.testTextInput.isVisible, isFalse);
  });
}
