import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/constants.dart';
import '../../core/friendly_errors.dart';
import '../../core/theme.dart';
import '../../widgets/media_source_sheet.dart';
import '../../models/announcement_model.dart';
import '../../providers/announcement_provider.dart';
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
    this.bytes,
  });

  final File file;
  final AnnouncementMediaType type;
  final String extension;
  final Uint8List? bytes;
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
  final _honoreeController = TextEditingController();
  final _eventTimeController = TextEditingController();
  final _locationNameController = TextEditingController();
  final _locationAddressController = TextEditingController();
  final _ceremonyLocationController = TextEditingController();
  final _ceremonyTimeController = TextEditingController();
  final _receptionLocationController = TextEditingController();
  final _receptionTimeController = TextEditingController();
  final _visitationLocationController = TextEditingController();
  final _visitationTimeController = TextEditingController();
  final _burialLocationController = TextEditingController();
  final _burialTimeController = TextEditingController();
  final _flowersController = TextEditingController();

  AnnouncementCategory _category = AnnouncementCategory.celebration;
  DateTime? _eventDate;
  bool _rsvpEnabled = true;
  final List<_PendingMedia> _media = [];
  bool _saving = false;
  bool _isPublic = false;

  @override
  void dispose() {
    _titleController.dispose();
    _customTitleController.dispose();
    _bodyController.dispose();
    _honoreeController.dispose();
    _eventTimeController.dispose();
    _locationNameController.dispose();
    _locationAddressController.dispose();
    _ceremonyLocationController.dispose();
    _ceremonyTimeController.dispose();
    _receptionLocationController.dispose();
    _receptionTimeController.dispose();
    _visitationLocationController.dispose();
    _visitationTimeController.dispose();
    _burialLocationController.dispose();
    _burialTimeController.dispose();
    _flowersController.dispose();
    super.dispose();
  }

  bool get _showsEventDetails =>
      _category == AnnouncementCategory.wedding ||
      _category == AnnouncementCategory.celebration ||
      _category == AnnouncementCategory.passing ||
      _category == AnnouncementCategory.birth ||
      _category == AnnouncementCategory.custom;

  bool get _showsWeddingFields => _category == AnnouncementCategory.wedding;
  bool get _showsBirthdayFields => _category == AnnouncementCategory.celebration;
  bool get _showsPassingFields => _category == AnnouncementCategory.passing;
  bool get _showsBirthFields => _category == AnnouncementCategory.birth;

  String get _photoButtonLabel {
    switch (_category) {
      case AnnouncementCategory.wedding:
        return 'Couple photo';
      case AnnouncementCategory.passing:
        return 'Photo';
      case AnnouncementCategory.birth:
        return 'Baby photo';
      default:
        return 'Photo';
    }
  }

  String get _flyerButtonLabel {
    switch (_category) {
      case AnnouncementCategory.wedding:
      case AnnouncementCategory.celebration:
        return 'Invitation';
      case AnnouncementCategory.passing:
        return 'Service card';
      default:
        return 'Card or flyer';
    }
  }

  Future<void> _pickEventDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _eventDate ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 5),
    );
    if (picked != null) setState(() => _eventDate = picked);
  }

  Future<void> _addMedia(AnnouncementMediaType type) async {
    if (_media.length >= maxAnnouncementMedia) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('You can attach up to $maxAnnouncementMedia items.')),
      );
      return;
    }

    final choice = await showMediaSourceSheet(context, videos: false);
    final PickedMedia? picked;
    try {
      picked = await pickFromChoice(choice);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(friendlyError(e))),
      );
      return;
    }
    if (picked == null || !mounted) return;
    final media = picked;
    if (choice == MediaChoice.takePhoto && media.bytes != null) {
      final keep = await confirmCapturedPhoto(context, media.bytes!);
      if (keep != true || !mounted) return;
    }
    setState(() {
      _media.add(
        _PendingMedia(
          file: File(media.file.path),
          type: type,
          extension: media.extension,
          bytes: media.bytes,
        ),
      );
    });
  }

  AnnouncementEventDetails? _buildEventDetails() {
    if (!_showsEventDetails) return null;
    final details = AnnouncementEventDetails(
      rsvpEnabled: _rsvpEnabled &&
          (_showsWeddingFields ||
              _showsBirthdayFields ||
              _showsPassingFields ||
              _category == AnnouncementCategory.custom),
      eventDateMs: _eventDate?.millisecondsSinceEpoch,
      eventTimeText: _eventTimeController.text,
      locationName: _locationNameController.text,
      locationAddress: _locationAddressController.text,
      honoreeNames: _honoreeController.text,
      ceremonyLocation: _ceremonyLocationController.text,
      ceremonyTime: _ceremonyTimeController.text,
      receptionLocation: _receptionLocationController.text,
      receptionTime: _receptionTimeController.text,
      visitationLocation: _visitationLocationController.text,
      visitationTime: _visitationTimeController.text,
      burialLocation: _burialLocationController.text,
      burialTime: _burialTimeController.text,
      flowersOrDonations: _flowersController.text,
    );
    return details.hasContent ? details : null;
  }

  Future<void> _submit() async {
    final group = ref.read(selectedGroupProvider);
    final user = ref.read(authStateProvider).valueOrNull;
    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    if (group == null || user == null || _saving) return;

    final title = _titleController.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please add a headline.')),
      );
      return;
    }

    final customTitle = _customTitleController.text.trim();
    if (_category == AnnouncementCategory.custom && customTitle.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please say what kind of news it is.')),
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
            fileName: item.type == AnnouncementMediaType.flyer
                ? _flyerButtonLabel
                : null,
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
              eventDetails: _buildEventDetails(),
              pinned: true,
              media: uploaded,
              createdAt: DateTime.now().millisecondsSinceEpoch,
              isPublic: _isPublic,
            ),
          );
      if (mounted) context.pop();
    } catch (err) {
      if (mounted) {
        final message =
            '${friendlyError(err)} Your news was not shared.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            duration: const Duration(seconds: 10),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(
    TextEditingController controller, {
    required String label,
    String? hint,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: TextField(
        controller: controller,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(labelText: label, hintText: hint),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Add family news'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'What’s the news about?',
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
                  onSelected: (_) => setState(() {
                    _category = category;
                    if (category == AnnouncementCategory.birth) {
                      _rsvpEnabled = false;
                    } else if (category == AnnouncementCategory.wedding ||
                        category == AnnouncementCategory.celebration ||
                        category == AnnouncementCategory.passing) {
                      _rsvpEnabled = true;
                    }
                  }),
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
                labelText: 'What kind of news?',
                hintText: 'Graduation, retirement, reunion…',
              ),
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _titleController,
            maxLength: maxAnnouncementTitleLength,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Headline',
              hintText: switch (_category) {
                AnnouncementCategory.wedding => 'Maya & James are getting married',
                AnnouncementCategory.celebration => "Maya's 30th birthday party",
                AnnouncementCategory.passing => 'In loving memory of Grandma Rose',
                AnnouncementCategory.birth => 'Baby Maya arrived this morning',
                _ => 'Share the news with your family',
              },
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _bodyController,
            maxLength: maxAnnouncementBodyLength,
            minLines: 3,
            maxLines: 8,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Message (optional)',
              hintText: 'Add a personal note for the family.',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Photos (optional)',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _addMedia(AnnouncementMediaType.photo),
                  icon: const Icon(Icons.photo),
                  label: Text(_photoButtonLabel),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _addMedia(AnnouncementMediaType.flyer),
                  icon: const Icon(Icons.description_outlined),
                  label: Text(_flyerButtonLabel),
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
                        child: item.bytes != null
                            ? Image.memory(
                                item.bytes!,
                                width: 88,
                                height: 88,
                                fit: BoxFit.cover,
                              )
                            : Image.file(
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
                        Positioned(
                          left: 4,
                          bottom: 4,
                          child: Text(
                            _flyerButtonLabel,
                            style: const TextStyle(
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
          if (_showsEventDetails) ...[
            const SizedBox(height: 16),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 12),
              shape: const Border(),
              collapsedShape: const Border(),
              title: const Text(
                'Add the date, place and names',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text('Optional'),
              children: [
            if (_showsWeddingFields)
              _field(
                _honoreeController,
                label: 'Couple names',
                hint: 'Maya & James',
              ),
            if (_showsBirthdayFields)
              _field(
                _honoreeController,
                label: 'Birthday person',
                hint: 'Maya',
              ),
            if (_showsBirthFields)
              _field(
                _honoreeController,
                label: 'Baby name',
                hint: 'Maya',
              ),
            if (_showsPassingFields)
              _field(
                _honoreeController,
                label: 'Name of loved one',
                hint: 'Rose Haddad',
              ),
            if (_category == AnnouncementCategory.custom)
              _field(
                _honoreeController,
                label: 'Who is this for?',
                hint: 'Optional',
              ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                _showsPassingFields
                    ? 'Service date'
                    : _showsBirthFields
                        ? 'Birth date'
                        : 'Event date',
              ),
              subtitle: Text(
                _eventDate == null
                    ? 'Tap to choose a date'
                    : formatAnnouncementDate(_eventDate!.millisecondsSinceEpoch),
              ),
              trailing: const Icon(Icons.calendar_today),
              onTap: _pickEventDate,
            ),
            _field(
              _eventTimeController,
              label: 'Time',
              hint: '2:00 PM',
            ),
            if (_showsWeddingFields) ...[
              _field(
                _ceremonyLocationController,
                label: 'Ceremony place',
                hint: 'St. George Church',
              ),
              _field(
                _ceremonyTimeController,
                label: 'Ceremony time',
                hint: '3:00 PM',
              ),
              _field(
                _receptionLocationController,
                label: 'Reception place',
                hint: 'Cedar Restaurant',
              ),
              _field(
                _receptionTimeController,
                label: 'Reception time',
                hint: '6:00 PM',
              ),
            ],
            if (_showsBirthdayFields || _category == AnnouncementCategory.custom) ...[
              _field(
                _locationNameController,
                label: 'Place',
                hint: 'Home / restaurant name',
              ),
              _field(
                _locationAddressController,
                label: 'Address',
                hint: 'Optional',
              ),
            ],
            if (_showsBirthFields)
              _field(
                _locationNameController,
                label: 'Hospital / place',
                hint: 'Optional',
              ),
            if (_showsPassingFields) ...[
              _field(
                _visitationLocationController,
                label: 'Visitation place',
                hint: 'Funeral home name',
              ),
              _field(
                _visitationTimeController,
                label: 'Visitation time',
                hint: 'Friday 4–8 PM',
              ),
              _field(
                _ceremonyLocationController,
                label: 'Service place',
                hint: 'Church or hall',
              ),
              _field(
                _ceremonyTimeController,
                label: 'Service time',
                hint: 'Saturday 11:00 AM',
              ),
              _field(
                _burialLocationController,
                label: 'Burial place',
                hint: 'Optional',
              ),
              _field(
                _burialTimeController,
                label: 'Burial time',
                hint: 'Optional',
              ),
              _field(
                _receptionLocationController,
                label: 'Gathering afterwards',
                hint: 'Optional gathering place',
              ),
              _field(
                _flowersController,
                label: 'Flowers / donations',
                hint: 'In lieu of flowers, donate to…',
              ),
            ],
              ],
            ),
            if (_showsWeddingFields ||
                _showsBirthdayFields ||
                _showsPassingFields ||
                _category == AnnouncementCategory.custom) ...[
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Ask who is coming'),
                subtitle: const Text('Family can answer yes or no, and how many people'),
                value: _rsvpEnabled,
                onChanged: (v) => setState(() => _rsvpEnabled = v),
              ),
            ],
          ],
          if (ref.watch(canUsePublicNewsProvider)) ...[
            const SizedBox(height: 16),
            const Text(
              'Who can see it?',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final public in [false, true])
                  ChoiceChip(
                    label: Text(public ? 'Everyone on FamilyLine' : 'My family'),
                    avatar: Icon(public ? Icons.public : Icons.home, size: 16),
                    selected: _isPublic == public,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _isPublic = public),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _isPublic
                  ? 'Every family will see this, with your name, photos, dates and places. '
                      'Leave out home addresses and children’s details. '
                      'Only your family can say if they are coming.'
                  : 'Your family and the families linked to it will see this.',
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ],
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: _saving ? null : _submit,
            child: Text(
              _saving
                  ? 'Sharing…'
                  : _isPublic
                      ? 'Share with everyone'
                      : 'Share with family',
            ),
          ),
        ],
      ),
    );
  }
}
