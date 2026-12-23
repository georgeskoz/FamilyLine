import 'dart:io';

import 'package:familyline/widgets/media_source_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _permissions = MethodChannel('flutter.baseflow.com/permissions/methods');
const _picker = MethodChannel('plugins.flutter.io/image_picker');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory dir;
  late int permissionRequests;
  String? pickedPath;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('media_source_test');
    permissionRequests = 0;
    pickedPath = null;
    // Every permission is refused.
    messenger.setMockMethodCallHandler(_permissions, (call) async {
      if (call.method != 'requestPermissions') return null;
      permissionRequests++;
      return {for (final p in call.arguments as List) p as int: 0};
    });
    messenger.setMockMethodCallHandler(_picker, (_) async => pickedPath);
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(_permissions, null);
    messenger.setMockMethodCallHandler(_picker, null);
    dir.deleteSync(recursive: true);
  });

  File write(String name, List<int> bytes) =>
      File('${dir.path}/$name')..writeAsBytesSync(bytes);

  test('a refused camera explains how to turn it on', () async {
    await expectLater(
      pickFromChoice(MediaChoice.takePhoto),
      throwsA(isA<MediaPickException>()
          .having((e) => e.message, 'message', contains('Settings'))),
    );
  });

  test('the photo library works without asking for permission', () async {
    pickedPath = write('a.png', [1, 2, 3]).path;
    final picked = await pickFromChoice(MediaChoice.photoLibrary);
    expect(permissionRequests, 0);
    expect(picked!.extension, 'png');
    expect(picked.bytes, [1, 2, 3]);
    expect(picked.durationSeconds, 0);
  });

  test('a video is copied and survives an unknown length', () async {
    pickedPath = write('clip.mov', [4, 5]).path;
    final picked = await pickFromChoice(MediaChoice.videoLibrary);
    expect(picked!.isVideo, isTrue);
    expect(picked.extension, 'mov');
    expect(picked.bytes, isNull);
    expect(File(picked.file.path).readAsBytesSync(), [4, 5]);
    expect(picked.durationSeconds, 0);
  });

  test('empty and oversized files are refused', () async {
    pickedPath = write('empty.jpg', []).path;
    await expectLater(
      pickFromChoice(MediaChoice.photoLibrary),
      throwsA(isA<MediaPickException>()),
    );
    final big = write('big.mp4', []);
    big.openSync(mode: FileMode.write)
      ..truncateSync(maxMediaBytes)
      ..closeSync();
    pickedPath = big.path;
    await expectLater(
      pickFromChoice(MediaChoice.videoLibrary),
      throwsA(isA<MediaPickException>()
          .having((e) => e.message, 'message', contains('500 MB'))),
    );
  });

  test('cancelling the picker is not an error', () async {
    expect(await pickFromChoice(MediaChoice.photoLibrary), isNull);
  });
}
