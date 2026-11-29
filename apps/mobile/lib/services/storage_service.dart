import 'dart:io';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

class StorageService {
  StorageService(this._storage);

  final FirebaseStorage _storage;
  final _uuid = const Uuid();

  Future<String> uploadProfilePhoto(String uid, File file, {String extension = 'jpg'}) async {
    final ref = _storage.ref().child('users/$uid/profile.$extension');
    return _put(ref, file, extension);
  }

  Future<String> uploadMomentMedia({
    required String groupId,
    required String uid,
    required File file,
    required String extension,
  }) async {
    final id = _uuid.v4();
    final ref = _storage.ref().child('moments/$groupId/$uid/$id.$extension');
    return _put(ref, file, extension);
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
    return _put(ref, file, extension);
  }

  Future<String> uploadGalleryMedia({
    required String groupId,
    required String albumId,
    required File file,
    required String extension,
  }) async {
    final id = _uuid.v4();
    final ref = _storage.ref().child('gallery/$groupId/$albumId/$id.$extension');
    return _put(ref, file, extension);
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
  }) async {
    final ref = _storage.ref().child('chats/$chatId/media/$messageId.$extension');
    return _put(ref, file, extension);
  }

  Future<String> _put(Reference ref, File file, String extension) async {
    final meta = SettableMetadata(contentType: _contentType(extension));
    if (_contentType(extension).startsWith('video/')) {
      await ref.putFile(file, meta);
    } else {
      await ref.putData(await file.readAsBytes(), meta);
    }
    return ref.getDownloadURL();
  }

  String _contentType(String extension) {
    switch (extension.toLowerCase()) {
      case 'mp4':
      case 'm4v':
        return 'video/mp4';
      case 'mov':
        return 'video/quicktime';
      case 'png':
        return 'image/png';
      case 'heic':
      case 'heif':
        return 'image/heic';
      case 'webp':
        return 'image/webp';
      case 'gif':
        return 'image/gif';
      default:
        return 'image/jpeg';
    }
  }
}

final storageServiceProvider = Provider<StorageService>((ref) {
  return StorageService(FirebaseStorage.instance);
});
