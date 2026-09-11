import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/constants.dart';
import '../../models/announcement_model.dart';
import '../../providers/groups_provider.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/storage_service.dart';
import 'widgets/announcement_card.dart';

class _PendingMedia {
  const _PendingMedia({
    required this.file,
    required this.type,
    required this.extension,
  });

  final File file;
  final AnnouncementMediaType type;
  final String extension;
}

class CreateAnnouncementScreen extends ConsumerStatefulWidget {
  const CreateAnnouncementScreen({super.key});

  @override
  ConsumerState<CreateAnnouncementScreen> createState() =>
      _CreateAnnouncementScreenState();
}

class _CreateAnnouncementScreenState
    extends ConsumerState<CreateAnnouncementScreen> {
  final _titleController = TextEditingController();
  final _customTitleController = TextEditingController();
  final _bodyController = TextEditingController();
  final _picker = ImagePicker();
  AnnouncementCategory _category = AnnouncementCategory.celebration;
  final List<_PendingMedia> _media = [];
  bool _saving = false;

  @override
  void dispose() {
    _titleController.dispose();
    _customTitleController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  Future<void> _addMedia(AnnouncementMediaType type) async {
    if (_media.length >= maxAnnouncementMedia) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('You can attach up to $maxAnnouncementMedia items.')),
      );
      return;
    }

    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
    );
    if (picked == null) return;
    setState(() {
      _media.add(
        _PendingMedia(
          file: File(picked.path),
          type: type,
          extension: 'jpg',
        ),
      );
    });
  }

  Future<void> _submit() async {
    final group = ref.read(selectedGroupProvider);
    final user = ref.read(authStateProvider).valueOrNull;
    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    if (group == null || user == null || _saving) return;

    final title = _titleController.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please add a title.')),
      );
      return;
    }

    final customTitle = _customTitleController.text.trim();
    if (_category == AnnouncementCategory.custom && customTitle.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please add an announcement title for Custom / Other.')),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      final uploaded = <AnnouncementMedia>[];
      for (final item in _media) {
        final url = await ref.read(storageServiceProvider).uploadAnnouncementMedia(
              groupId: group.id,
              uid: user.uid,
              file: item.file,
              extension: item.extension,
            );
        uploaded.add(
          AnnouncementMedia(
            type: item.type,
            url: url,
            fileName: item.type == AnnouncementMediaType.flyer ? 'Flyer' : null,
          ),
        );
      }

      await ref.read(firestoreServiceProvider).createAnnouncement(
            AnnouncementModel(
              id: '',
              groupId: group.id,
              groupName: group.name,
              authorUid: user.uid,
              authorName: profile?.displayName.isNotEmpty == true
                  ? profile!.displayName
                  : (user.displayName ?? 'Family member'),
              title: title,
              body: _bodyController.text.trim(),
              category: _category,
              customTitle: _category == AnnouncementCategory.custom
                  ? customTitle
                  : null,
              pinned: true,
              media: uploaded,
              createdAt: DateTime.now().millisecondsSinceEpoch,
            ),
          );
      if (mounted) context.pop();
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(err.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('New announcement'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _submit,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Post'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Major family event',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final category in createAnnouncementCategories)
                ChoiceChip(
                  label: Text(announcementCategoryLabel(category)),
                  avatar: Icon(announcementCategoryIcon(category), size: 16),
                  selected: _category == category,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _category = category),
                ),
            ],
          ),
          if (_category == AnnouncementCategory.custom) ...[
            const SizedBox(height: 16),
            TextField(
              controller: _customTitleController,
              maxLength: maxAnnouncementCustomTitleLength,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Announcement title',
                hintText: 'e.g. Graduation, Retirement, Reunion...',
              ),
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _titleController,
            maxLength: maxAnnouncementTitleLength,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Title',
              hintText: 'Baby Maya arrived this morning',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _bodyController,
            maxLength: maxAnnouncementBodyLength,
            minLines: 4,
            maxLines: 8,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Details',
              hintText: 'Share the news with your family. Photos and flyers are optional.',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _addMedia(AnnouncementMediaType.photo),
                  icon: const Icon(Icons.photo),
                  label: const Text('Photo'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _addMedia(AnnouncementMediaType.flyer),
                  icon: const Icon(Icons.description_outlined),
                  label: const Text('Flyer'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                ),
              ),
            ],
          ),
          if (_media.isNotEmpty) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 88,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _media.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, index) {
                  final item = _media[index];
                  return Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.file(
                          item.file,
                          width: 88,
                          height: 88,
                          fit: BoxFit.cover,
                        ),
                      ),
                      Positioned(
                        right: 0,
                        top: 0,
                        child: IconButton.filled(
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.black54,
                            foregroundColor: Colors.white,
                            minimumSize: const Size(28, 28),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          iconSize: 16,
                          onPressed: () => setState(() => _media.removeAt(index)),
                          icon: const Icon(Icons.close),
                        ),
                      ),
                      if (item.type == AnnouncementMediaType.flyer)
                        const Positioned(
                          left: 4,
                          bottom: 4,
                          child: Text(
                            'Flyer',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              shadows: [Shadow(color: Colors.black54, blurRadius: 4)],
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: _saving ? null : _submit,
            child: Text(_saving ? 'Posting…' : 'Pin announcement'),
          ),
        ],
      ),
    );
  }
}
