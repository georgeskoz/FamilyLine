import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;

import 'firestore_service.dart';
import 'storage_errors.dart';
import 'storage_service.dart';

/// Sharp enough for a tile on the Home photo wall.
const _longestSide = 480;

/// Every relative downloads this with the family list, so it stays small.
const maxInlinePhotoLength = 80 * 1024;

/// Saves a new profile picture. It goes to online file storage when FamilyLine
/// has it. Until then a small copy is saved with the profile itself.
Future<void> saveProfilePhoto({
  required StorageService storage,
  required FirestoreService firestore,
  required String uid,
  required File file,
  required String extension,
  Duration patience = const Duration(seconds: 30),
}) async {
  String photo;
  try {
    photo = await storage
        .uploadProfilePhoto(uid, file, extension: extension)
        .timeout(patience);
  } catch (err) {
    if (err is! StorageUploadException && err is! TimeoutException) rethrow;
    final small = await _smallCopy(file);
    if (small == null) rethrow;
    photo = small;
  }
  // Offline, Firestore waits for a connection instead of failing.
  await firestore.updateProfilePhoto(uid, photo).timeout(patience);
}

Future<String?> _smallCopy(File file) async {
  try {
    return await inlinePhoto(await file.readAsBytes());
  } catch (err) {
    // ignore: avoid_print
    print('[Photo] could not make a small copy: $err');
    return null;
  }
}

/// A small JPEG of [bytes] as a `data:` address.
Future<String> inlinePhoto(Uint8List bytes) async {
  // The phone's own decoder turns the picture upright and reads every format
  // the phone can show.
  final codec = await ui.instantiateImageCodec(bytes);
  final full = (await codec.getNextFrame()).image;
  codec.dispose();
  final scale = min(1.0, _longestSide / max(full.width, full.height));
  final width = max(1, (full.width * scale).round());
  final height = max(1, (full.height * scale).round());

  final recorder = ui.PictureRecorder();
  final area = ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
  ui.Canvas(recorder)
    // JPEG has no see-through parts; they would turn black.
    ..drawRect(area, ui.Paint()..color = const ui.Color(0xFFFFFFFF))
    ..drawImageRect(
      full,
      ui.Rect.fromLTWH(0, 0, full.width.toDouble(), full.height.toDouble()),
      area,
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
  final picture = recorder.endRecording();
  final small = await picture.toImage(width, height);
  picture.dispose();
  full.dispose();
  final pixels = (await small.toByteData())!;
  small.dispose();

  final image = img.Image.fromBytes(
    width: width,
    height: height,
    bytes: pixels.buffer,
    numChannels: 4,
  );
  for (var quality = 75;; quality -= 15) {
    final text = 'data:image/jpeg;base64,${base64Encode(img.encodeJpg(image, quality: quality))}';
    if (text.length <= maxInlinePhotoLength || quality <= 30) return text;
  }
}
