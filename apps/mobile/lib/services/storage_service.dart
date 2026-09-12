import 'dart:io';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

class StorageService {
  StorageService(this._storage);

  final FirebaseStorage _storage;
  final _uuid = const Uuid();

  Future<String> uploadProfilePhoto(String uid, File file) async {
    final ref = _storage.ref().child('users/$uid/profile.jpg');
    await ref.putFile(file);
    return ref.getDownloadURL();
  }

  Future<String> uploadMomentMedia({
    required String groupId,
    required String uid,
    required File file,
    required String extension,
  }) async {
    final id = _uuid.v4();
    final ref = _storage.ref().child('moments/$groupId/$uid/$id.$extension');
    await ref.putFile(file);
    return ref.getDownloadURL();
  }

  Future<String> uploadAnnouncementMedia({
    required String groupId,
    required String uid,
    required File file,
    required String extension,
  }) async {
    final id = _uuid.v4();
    final ref =
        _storage.ref().child('announcements/$groupId/$uid/$id.$extension');
    await ref.putFile(file);
    return ref.getDownloadURL();
  }

  Future<String> uploadGalleryMedia({
    required String groupId,
    required String albumId,
    required File file,
    required String extension,
  }) async {
    final id = _uuid.v4();
    final ref = _storage.ref().child('gallery/$groupId/$albumId/$id.$extension');
    await ref.putFile(file);
    return ref.getDownloadURL();
  }

  Future<String> uploadChatVoice({
    required String chatId,
    required String messageId,
    required File file,
  }) async {
    final ref = _storage.ref().child('chats/$chatId/voice/$messageId.m4a');
    await ref.putFile(file, SettableMetadata(contentType: 'audio/mp4'));
    return ref.getDownloadURL();
  }

  Future<String> uploadChatMedia({
    required String chatId,
    required String messageId,
    required File file,
    required String extension,
    String? contentType,
  }) async {
    final ref = _storage.ref().child('chats/$chatId/media/$messageId.$extension');
    await ref.putFile(
      file,
      contentType != null ? SettableMetadata(contentType: contentType) : null,
    );
    return ref.getDownloadURL();
  }
}

final storageServiceProvider = Provider<StorageService>((ref) {
  return StorageService(FirebaseStorage.instance);
});
