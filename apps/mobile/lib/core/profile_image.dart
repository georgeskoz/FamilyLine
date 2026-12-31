import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';

/// Until online file storage exists, a small profile picture is saved as text
/// (a `data:` address) in the same field that otherwise holds its web address.
bool isInlinePhoto(String photo) => photo.startsWith('data:');

/// The photo if it is short enough to copy into a chat or a link, or nothing.
/// Pictures saved as text are read from the family roster instead.
String linkablePhoto(String? photo) =>
    photo == null || isInlinePhoto(photo) ? '' : photo;

const _maxDecoded = 100;
final _decoded = <String, ImageProvider?>{};

/// The picture behind someone's `photoURL`, or null when there is none.
ImageProvider? profileImage(String? photo) {
  if (photo == null || photo.isEmpty) return null;
  if (!isInlinePhoto(photo)) return CachedNetworkImageProvider(photo);
  // Flutter only recognises a picture it has already drawn if it gets the same
  // bytes object, so without this it would flicker each time a screen changes.
  final image = _decoded.containsKey(photo) ? _decoded.remove(photo) : _decode(photo);
  if (_decoded.length >= _maxDecoded) _decoded.remove(_decoded.keys.first);
  return _decoded[photo] = image;
}

ImageProvider? _decode(String photo) {
  try {
    return MemoryImage(base64Decode(photo.substring(photo.indexOf(',') + 1)));
  } on FormatException {
    return null;
  }
}
