import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/constants.dart';
import '../../core/friendly_errors.dart';
import '../../core/theme.dart';
import '../../l10n/l10n.dart';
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
        return l10n.couplePhoto;
      case AnnouncementCategory.passing:
        return l10n.photo;
      case AnnouncementCategory.birth:
        return l10n.babyPhoto;
      default:
        return l10n.photo;
    }
  }

  String get _flyerButtonLabel {
    switch (_category) {
      case AnnouncementCategory.wedding:
      case AnnouncementCategory.celebration:
        return l10n.invitation;
      case AnnouncementCategory.passing:
        return l10n.serviceCard;
      default:
        return l10n.cardOrFlyer;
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
        SnackBar(content: Text(l10n.youCanAttachUpToItems(maxAnnouncementMedia))),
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
        SnackBar(content: Text(l10n.pleaseAddAHeadline)),
      );
      return;
    }

    final customTitle = _customTitleController.text.trim();
    if (_category == AnnouncementCategory.custom && customTitle.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.pleaseSayWhatKindOfNews)),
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
            l10n.yourNewsWasNotShared(friendlyError(err));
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
        title: Text(l10n.addFamilyNews),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            l10n.whatsTheNewsAbout,
            style: const TextStyle(fontWeight: FontWeight.w700),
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
              decoration: InputDecoration(
                labelText: l10n.whatKindOfNews,
                hintText: l10n.graduationRetirementReunion,
              ),
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _titleController,
            maxLength: maxAnnouncementTitleLength,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: l10n.headline,
              hintText: switch (_category) {
                AnnouncementCategory.wedding => l10n.mayaJamesAreGettingMarried,
                AnnouncementCategory.celebration => l10n.mayas30thBirthdayParty,
                AnnouncementCategory.passing => l10n.inLovingMemoryOfGrandmaRose,
                AnnouncementCategory.birth => l10n.babyMayaArrivedThisMorning,
                _ => l10n.shareTheNewsWithYourFamily,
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
            decoration: InputDecoration(
              labelText: l10n.messageOptional,
              hintText: l10n.addAPersonalNoteForThe,
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            l10n.photosOptional,
            style: const TextStyle(fontWeight: FontWeight.w600),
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
              title: Text(
                l10n.addTheDatePlaceAndNames,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(l10n.optional),
              children: [
            if (_showsWeddingFields)
              _field(
                _honoreeController,
                label: l10n.coupleNames,
                hint: l10n.mayaJames,
              ),
            if (_showsBirthdayFields)
              _field(
                _honoreeController,
                label: l10n.birthdayPerson,
                hint: 'Maya',
              ),
            if (_showsBirthFields)
              _field(
                _honoreeController,
                label: l10n.babyName,
                hint: 'Maya',
              ),
            if (_showsPassingFields)
              _field(
                _honoreeController,
                label: l10n.nameOfLovedOne,
                hint: 'Rose Haddad',
              ),
            if (_category == AnnouncementCategory.custom)
              _field(
                _honoreeController,
                label: l10n.whoIsThisFor,
                hint: l10n.optional,
              ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                _showsPassingFields
                    ? l10n.serviceDate
                    : _showsBirthFields
                        ? l10n.birthDate
                        : l10n.eventDate,
              ),
              subtitle: Text(
                _eventDate == null
                    ? l10n.tapToChooseADate
                    : formatAnnouncementDate(_eventDate!.millisecondsSinceEpoch),
              ),
              trailing: const Icon(Icons.calendar_today),
              onTap: _pickEventDate,
            ),
            _field(
              _eventTimeController,
              label: l10n.time,
              hint: l10n.n200Pm,
            ),
            if (_showsWeddingFields) ...[
              _field(
                _ceremonyLocationController,
                label: l10n.ceremonyPlace,
                hint: l10n.stGeorgeChurch,
              ),
              _field(
                _ceremonyTimeController,
                label: l10n.ceremonyTime,
                hint: l10n.n300Pm,
              ),
              _field(
                _receptionLocationController,
                label: l10n.receptionPlace,
                hint: l10n.cedarRestaurant,
              ),
              _field(
                _receptionTimeController,
                label: l10n.receptionTime,
                hint: l10n.n600Pm,
              ),
            ],
            if (_showsBirthdayFields || _category == AnnouncementCategory.custom) ...[
              _field(
                _locationNameController,
                label: l10n.place,
                hint: l10n.homeRestaurantName,
              ),
              _field(
                _locationAddressController,
                label: l10n.address,
                hint: l10n.optional,
              ),
            ],
            if (_showsBirthFields)
              _field(
                _locationNameController,
                label: l10n.hospitalPlace,
                hint: l10n.optional,
              ),
            if (_showsPassingFields) ...[
              _field(
                _visitationLocationController,
                label: l10n.visitationPlace,
                hint: l10n.funeralHomeName,
              ),
              _field(
                _visitationTimeController,
                label: l10n.visitationTime,
                hint: l10n.friday48Pm,
              ),
              _field(
                _ceremonyLocationController,
                label: l10n.servicePlace,
                hint: l10n.churchOrHall,
              ),
              _field(
                _ceremonyTimeController,
                label: l10n.serviceTime,
                hint: l10n.saturday1100Am,
              ),
              _field(
                _burialLocationController,
                label: l10n.burialPlace,
                hint: l10n.optional,
              ),
              _field(
                _burialTimeController,
                label: l10n.burialTime,
                hint: l10n.optional,
              ),
              _field(
                _receptionLocationController,
                label: l10n.gatheringAfterwards,
                hint: l10n.optionalGatheringPlace,
              ),
              _field(
                _flowersController,
                label: l10n.flowersDonations,
                hint: l10n.inLieuOfFlowersDonateTo,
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
                title: Text(l10n.askWhoIsComing),
                subtitle: Text(l10n.familyCanAnswerYesOrNo),
                value: _rsvpEnabled,
                onChanged: (v) => setState(() => _rsvpEnabled = v),
              ),
            ],
          ],
          if (ref.watch(canUsePublicNewsProvider)) ...[
            const SizedBox(height: 16),
            Text(
              l10n.whoCanSeeIt,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final public in [false, true])
                  ChoiceChip(
                    label: Text(public ? l10n.everyoneOnFamilyline : l10n.myFamily),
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
                  ? l10n.everyFamilyWillSeeThisWith
                  : l10n.yourFamilyAndTheFamiliesLinked,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ],
          const SizedBox(height: 24),
          ElevatedButton(
            onPressed: _saving ? null : _submit,
            child: Text(
              _saving
                  ? l10n.sharing
                  : _isPublic
                      ? l10n.shareWithEveryone
                      : l10n.shareWithFamily,
            ),
          ),
        ],
      ),
    );
  }
}
