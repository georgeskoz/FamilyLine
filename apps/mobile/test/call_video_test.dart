import 'package:familyline/screens/call/widgets/call_button.dart';
import 'package:familyline/screens/call/widgets/call_controls_panel.dart';
import 'package:familyline/services/call_video.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CallVideoState', () {
    const voice = CallVideoState(hasVideoLine: true);

    test('a voice call can switch once the other app announces its camera', () {
      expect(voice.canSwitch, isFalse);
      final ready = voice.withSignal({'me': true, 'them': false}, localUid: 'me');
      expect(ready.canSwitch, isTrue);
      expect(ready.isVideo, isFalse);
    });

    test('only the other person’s entry says whether their camera is on', () {
      final state = voice.withSignal({'me': false, 'them': true}, localUid: 'me');
      expect(state.peerCameraOn, isTrue);
      expect(state.cameraOn, isFalse);
      expect(voice.withSignal({'me': true}, localUid: 'me').isVideo, isFalse);
    });

    test('the call being deleted on hang up changes nothing', () {
      final on = voice.withSignal({'them': true}, localUid: 'me');
      expect(on.withSignal(null, localUid: 'me').peerCameraOn, isTrue);
    });

    test('a video call with an older app can still turn the camera off', () {
      const video = CallVideoState(
        cameraOn: true,
        peerCameraOn: true,
        hasVideoLine: true,
        startedAsVideo: true,
      );
      expect(video.canSwitch, isTrue);
    });

    test('an older caller who left no room for video can’t be switched', () {
      const state = CallVideoState(peerCanSwitch: true);
      expect(state.canSwitch, isFalse);
    });
  });

  group('CallControlsPanel', () {
    late List<String> taps;
    Future<void> show(
      WidgetTester tester, {
      bool cameraOn = false,
      VideoControl video = VideoControl.ready,
    }) {
      taps = [];
      return tester.pumpWidget(MaterialApp(
        home: Center(
          child: CallControlsPanel(
            speakerOn: true,
            cameraOn: cameraOn,
            muted: false,
            video: video,
            onSpeaker: () => taps.add('speaker'),
            onVideo: () => taps.add('video'),
            onMute: () => taps.add('mute'),
            onFlip: () => taps.add('flip'),
            onEnd: () => taps.add('end'),
          ),
        ),
      ));
    }

    testWidgets('every button does what its label says', (tester) async {
      await show(tester, cameraOn: true);
      for (final label in ['Speaker', 'Video', 'Mute', 'Flip', 'End']) {
        await tester.tap(find.text(label));
      }
      expect(taps, ['speaker', 'video', 'mute', 'flip', 'end']);
    });

    testWidgets('Flip shows only with the camera on, and End stays put',
        (tester) async {
      await show(tester);
      expect(find.text('Flip'), findsNothing);
      final voice = tester.getCenter(find.text('End'));
      await show(tester, cameraOn: true);
      expect(find.text('Flip'), findsOneWidget);
      expect(tester.getCenter(find.text('End')), voice);
    });

    testWidgets('Video waits for the call, but explains an older app',
        (tester) async {
      await show(tester, video: VideoControl.notYet);
      await tester.tap(find.text('Video'));
      expect(taps, isEmpty);
      await show(tester, video: VideoControl.unsupported);
      await tester.tap(find.text('Video'));
      expect(taps, ['video']);
    });

    testWidgets('fits a small phone with large text', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await show(tester, cameraOn: true);
      expect(tester.takeException(), isNull);
      expect(find.byType(CallButton), findsNWidgets(5));
    });
  });
}
