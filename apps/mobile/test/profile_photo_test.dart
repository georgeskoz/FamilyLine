import 'dart:convert';
import 'dart:io';

import 'package:familyline/core/profile_image.dart';
import 'package:familyline/models/family_member_model.dart';
import 'package:familyline/screens/dashboard/widgets/member_photo.dart';
import 'package:familyline/services/firestore_service.dart';
import 'package:familyline/services/profile_photo.dart';
import 'package:familyline/services/storage_errors.dart';
import 'package:familyline/services/storage_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

class _Storage extends Fake implements StorageService {
  _Storage(this.url);

  /// Null while FamilyLine has no online file storage.
  final String? url;

  @override
  Future<String> uploadProfilePhoto(String uid, File file, {String extension = 'jpg'}) async =>
      url ?? (throw const StorageUploadException('Not on yet', code: 'object-not-found'));
}

class _Firestore extends Fake implements FirestoreService {
  String? saved;

  @override
  Future<void> updateProfilePhoto(String uid, String photoURL) async => saved = photoURL;
}

/// A detailed picture the size of a phone photo.
File _photo(Directory folder, {int width = 3000, int height = 2000}) {
  final image = img.noise(img.Image(width: width, height: height), 60);
  return File('${folder.path}/me.jpg')..writeAsBytesSync(img.encodeJpg(image));
}

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync());
  tearDown(() => folder.deleteSync(recursive: true));

  Future<String?> save(WidgetTester tester, _Storage storage, File file) async {
    final firestore = _Firestore();
    await tester.runAsync(() => saveProfilePhoto(
          storage: storage,
          firestore: firestore,
          uid: 'me',
          file: file,
          extension: 'jpg',
        ));
    return firestore.saved;
  }

  testWidgets('without online storage, a small copy is saved with the profile', (tester) async {
    final saved = await save(tester, _Storage(null), _photo(folder));

    expect(saved, startsWith('data:image/jpeg;base64,'));
    expect(saved!.length, lessThanOrEqualTo(maxInlinePhotoLength));
    final small = img.decodeJpg(base64Decode(saved.split(',').last))!;
    expect((small.width, small.height), (480, 320));
  });

  testWidgets('online storage is used once it exists', (tester) async {
    const url = 'https://example.com/me.jpg';
    expect(await save(tester, _Storage(url), _photo(folder, width: 60, height: 40)), url);
  });

  testWidgets('a file that is not a picture keeps the reason it failed', (tester) async {
    final file = File('${folder.path}/me.jpg')..writeAsStringSync('hello');
    Object? error;
    await tester.runAsync(() async {
      try {
        await saveProfilePhoto(
          storage: _Storage(null),
          firestore: _Firestore(),
          uid: 'me',
          file: file,
          extension: 'jpg',
        );
      } catch (e) {
        error = e;
      }
    });
    expect(error, isA<StorageUploadException>());
  });

  testWidgets('the Home photo wall shows a picture saved with the profile', (tester) async {
    final photo =
        (await tester.runAsync(() => inlinePhoto(_photo(folder, width: 60, height: 40).readAsBytesSync())))!;
    Widget wall(String photo) => MaterialApp(
          home: MemberPhoto(
            initialsSize: 40,
            member: FamilyMemberModel(
              id: 'rose',
              groupId: 'g',
              uid: 'rose',
              displayName: 'Rose Bennett',
              relationship: Relationship.mother,
              photoURL: photo,
            ),
          ),
        );
    await tester.pumpWidget(wall(photo));
    await tester.runAsync(
      () => precacheImage(profileImage(photo)!, tester.element(find.byType(MemberPhoto))),
    );
    await tester.pump();
    expect(find.byType(RawImage), findsOneWidget);
    expect(find.text('RB'), findsNothing);

    await tester.pumpWidget(wall('data:image/jpeg;base64,not a picture'));
    expect(find.text('RB'), findsOneWidget);
  });

  test('a picture saved as text is reused, and never copied into chats or links', () {
    const photo = 'data:image/jpeg;base64,AAAA';
    expect(identical(profileImage(photo), profileImage(photo)), isTrue);
    expect(linkablePhoto(photo), '');
    expect(linkablePhoto(null), '');
    expect(linkablePhoto('https://example.com/a.jpg'), 'https://example.com/a.jpg');
  });
}
