import 'package:familyline/screens/call/widgets/call_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the circle and the word both work, as one named button',
      (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: CallButton(
            icon: Icons.mic,
            label: 'Mute',
            isOn: true,
            onTap: () => taps++,
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.mic));
    await tester.tap(find.text('Mute'));
    expect(taps, 2);
    expect(
      tester.getSemantics(find.byType(CallButton)),
      matchesSemantics(
        label: 'Mute',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasToggledState: true,
        isToggled: true,
        hasTapAction: true,
      ),
    );
  });
}
