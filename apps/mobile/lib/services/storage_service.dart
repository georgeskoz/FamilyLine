import 'dart:io';
import 'dart:typed_data';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import 'storage_errors.dart';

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
    await _guard(
      ref,
      () => ref.putFile(file, SettableMetadata(contentType: 'audio/mp4')),
    );
    return _downloadUrl(ref);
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
      await _guard(ref, () => ref.putFile(file, meta));
    } else {
      final Uint8List bytes;
      try {
        bytes = await file.readAsBytes();
      } on FileSystemException {
        throw const StorageUploadException(
          'That photo is no longer on this phone. Please pick it again.',
        );
      }
      if (bytes.isEmpty) {
        throw const StorageUploadException(
          'That file is empty. Please pick it again.',
        );
      }
      await _guard(ref, () => ref.putData(bytes, meta));
    }
    return _downloadUrl(ref);
  }

  Future<void> _guard(Reference ref, UploadTask Function() start) async {
    try {
      final snapshot = await start();
      if (snapshot.state != TaskState.success) {
        // ignore: avoid_print
        print('[Storage] upload of ${ref.fullPath} ended as ${snapshot.state.name}');
        throw const StorageUploadException(
          'We couldn’t send that. Please try again.',
          stage: StorageStage.upload,
        );
      }
    } on FirebaseException catch (e) {
      throw _wrap(e, ref, StorageStage.upload);
    }
  }

  Future<String> _downloadUrl(Reference ref) async {
    try {
      return await ref.getDownloadURL();
    } on FirebaseException catch (e) {
      throw _wrap(e, ref, StorageStage.downloadUrl);
    }
  }

  StorageUploadException _wrap(
    FirebaseException e,
    Reference ref,
    StorageStage stage,
  ) {
    // ignore: avoid_print
    print('[Storage] ${stage.name} failed for ${ref.bucket}/${ref.fullPath}: $e');
    return StorageUploadException(
      storageErrorMessage(
        code: e.code,
        stage: stage,
      ),
      code: e.code,
      stage: stage,
    );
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
