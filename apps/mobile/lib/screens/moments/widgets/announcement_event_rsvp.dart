import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/friendly_errors.dart';
import '../../../core/theme.dart';
import '../../../l10n/l10n.dart';
import '../../../models/announcement_model.dart';
import '../../../providers/announcement_provider.dart';
import '../../../services/auth_service.dart';
import '../../../services/firestore_service.dart';

class AnnouncementEventDetailsView extends StatelessWidget {
  const AnnouncementEventDetailsView({
    super.key,
    required this.announcement,
  });

  final AnnouncementModel announcement;

  @override
  Widget build(BuildContext context) {
    final details = announcement.eventDetails;
    if (details == null || !details.hasContent) return const SizedBox.shrink();

    final rows = <_DetailRow>[];
    final honoree = details.honoreeNames?.trim();
    if (honoree != null && honoree.isNotEmpty) {
      rows.add(_DetailRow(
        icon: Icons.person_outline,
        label: switch (announcement.category) {
          AnnouncementCategory.wedding => l10n.couple,
          AnnouncementCategory.celebration => l10n.birthday,
          AnnouncementCategory.passing => l10n.inMemoryOf,
          AnnouncementCategory.birth => l10n.baby,
          _ => l10n.forLabel,
        },
        value: honoree,
      ));
    }

    final date = formatAnnouncementDate(details.eventDateMs);
    if (date.isNotEmpty || (details.eventTimeText?.isNotEmpty ?? false)) {
      rows.add(_DetailRow(
        icon: Icons.event,
        label: l10n.when,
        value: [
          if (date.isNotEmpty) date,
          if (details.eventTimeText?.trim().isNotEmpty == true)
            details.eventTimeText!.trim(),
        ].join(' · '),
      ));
    }

    void addPlace(String label, String? place, String? time) {
      final parts = [
        if (place?.trim().isNotEmpty == true) place!.trim(),
        if (time?.trim().isNotEmpty == true) time!.trim(),
      ];
      if (parts.isEmpty) return;
      rows.add(_DetailRow(icon: Icons.place_outlined, label: label, value: parts.join(' · ')));
    }

    if (announcement.category == AnnouncementCategory.wedding) {
      addPlace(l10n.ceremony, details.ceremonyLocation, details.ceremonyTime);
      addPlace(l10n.reception, details.receptionLocation, details.receptionTime);
    } else if (announcement.category == AnnouncementCategory.passing) {
      addPlace(l10n.visitation, details.visitationLocation, details.visitationTime);
      addPlace(l10n.service, details.ceremonyLocation, details.ceremonyTime);
      addPlace(l10n.burial, details.burialLocation, details.burialTime);
      addPlace(l10n.reception, details.receptionLocation, details.receptionTime);
      if (details.flowersOrDonations?.trim().isNotEmpty == true) {
        rows.add(_DetailRow(
          icon: Icons.local_florist_outlined,
          label: l10n.flowersDonations,
          value: details.flowersOrDonations!.trim(),
        ));
      }
    } else {
      addPlace(
        l10n.where,
        details.locationName ?? details.ceremonyLocation,
        details.locationAddress,
      );
    }

    if (rows.isEmpty) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.announcementBorder.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(rows[i].icon, size: 18, color: AppColors.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        rows[i].label,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      Text(rows[i].value, style: const TextStyle(fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _DetailRow {
  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;
}

class AnnouncementRsvpSection extends ConsumerStatefulWidget {
  const AnnouncementRsvpSection({super.key, required this.announcement});

  final AnnouncementModel announcement;

  @override
  ConsumerState<AnnouncementRsvpSection> createState() =>
      _AnnouncementRsvpSectionState();
}

class _AnnouncementRsvpSectionState extends ConsumerState<AnnouncementRsvpSection> {
  AnnouncementRsvpStatus _status = AnnouncementRsvpStatus.yes;
  int _guestCount = 1;
  bool _ceremony = true;
  bool _reception = false;
  bool _saving = false;
  bool _hydrated = false;

  bool get _showParts {
    final c = widget.announcement.category;
    return c == AnnouncementCategory.wedding || c == AnnouncementCategory.passing;
  }

  String get _ceremonyLabel =>
      widget.announcement.category == AnnouncementCategory.passing
          ? l10n.service
          : l10n.ceremony;

  String get _receptionLabel =>
      widget.announcement.category == AnnouncementCategory.wedding
          ? l10n.reception
          : l10n.reception;

  @override
  Widget build(BuildContext context) {
    final details = widget.announcement.eventDetails;
    if (details == null || !details.rsvpEnabled) {
      return const SizedBox.shrink();
    }

    final rsvpsAsync = ref.watch(announcementRsvpsProvider(widget.announcement.id));
    final user = ref.watch(authStateProvider).valueOrNull;
    final profile = ref.watch(currentUserProfileProvider).valueOrNull;

    return rsvpsAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (_, __) => Text(l10n.weCouldntLoadWhoIsComing),
      data: (rsvps) {
        final matches =
            user == null ? const <AnnouncementRsvp>[] : rsvps.where((r) => r.uid == user.uid);
        final mine = matches.isEmpty ? null : matches.first;

        if (!_hydrated && mine != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || _hydrated) return;
            setState(() {
              _status = mine.status;
              _guestCount = mine.guestCount.clamp(1, 20);
              _ceremony = mine.attendingCeremony;
              _reception = mine.attendingReception;
              _hydrated = true;
            });
          });
        }

        final yesCount = rsvps
            .where((r) => r.status == AnnouncementRsvpStatus.yes)
            .fold<int>(0, (sum, r) => sum + r.guestCount);

        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(top: 16),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.announcementFill,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.announcementBorder, width: 1.5),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                l10n.areYouComing,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
              ),
              if (yesCount > 0) ...[
                const SizedBox(height: 4),
                Text(
                  yesCount == 1 ? l10n.n1PersonIsComingSoFar : l10n.peopleAreComingSoFar(yesCount),
                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  for (final status in AnnouncementRsvpStatus.values)
                    ChoiceChip(
                      label: Text(switch (status) {
                        AnnouncementRsvpStatus.yes => l10n.yes,
                        AnnouncementRsvpStatus.no => l10n.no,
                        AnnouncementRsvpStatus.maybe => l10n.maybe,
                      }),
                      selected: _status == status,
                      onSelected: (_) => setState(() => _status = status),
                    ),
                ],
              ),
              if (_status != AnnouncementRsvpStatus.no) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text(l10n.howManyPeople, style: const TextStyle(fontWeight: FontWeight.w600)),
                    const Spacer(),
                    IconButton(
                      tooltip: l10n.fewerPeople,
                      onPressed: _guestCount > 1
                          ? () => setState(() => _guestCount--)
                          : null,
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    Text('$_guestCount', style: const TextStyle(fontWeight: FontWeight.w800)),
                    IconButton(
                      tooltip: l10n.morePeople,
                      onPressed: _guestCount < 20
                          ? () => setState(() => _guestCount++)
                          : null,
                      icon: const Icon(Icons.add_circle_outline),
                    ),
                  ],
                ),
                if (_showParts) ...[
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(_ceremonyLabel),
                    value: _ceremony,
                    onChanged: (v) => setState(() => _ceremony = v ?? false),
                    controlAffinity: ListTileControlAffinity.leading,
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(_receptionLabel),
                    value: _reception,
                    onChanged: (v) => setState(() => _reception = v ?? false),
                    controlAffinity: ListTileControlAffinity.leading,
                  ),
                ],
              ],
              const SizedBox(height: 8),
              ElevatedButton(
                onPressed: _saving || user == null
                    ? null
                    : () async {
                        setState(() => _saving = true);
                        try {
                          await ref.read(firestoreServiceProvider).upsertAnnouncementRsvp(
                                announcementId: widget.announcement.id,
                                rsvp: AnnouncementRsvp(
                                  uid: user.uid,
                                  displayName: profile?.displayName.isNotEmpty == true
                                      ? profile!.displayName
                                      : (user.displayName ?? 'Family member'),
                                  status: _status,
                                  guestCount:
                                      _status == AnnouncementRsvpStatus.no ? 0 : _guestCount,
                                  attendingCeremony:
                                      _status != AnnouncementRsvpStatus.no && _ceremony,
                                  attendingReception:
                                      _status != AnnouncementRsvpStatus.no && _reception,
                                  updatedAt: DateTime.now().millisecondsSinceEpoch,
                                ),
                              );
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(l10n.yourAnswerIsSaved)),
                            );
                          }
                        } catch (err) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  friendlyError(err, fallback: l10n.weCouldntSaveYourAnswerPlease),
                                ),
                              ),
                            );
                          }
                        } finally {
                          if (mounted) setState(() => _saving = false);
                        }
                      },
                child: Text(_saving ? l10n.saving : l10n.saveMyAnswer),
              ),
              if (rsvps.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  l10n.whoHasAnswered,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                for (final r in rsvps)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      [
                        r.displayName,
                        switch (r.status) {
                          AnnouncementRsvpStatus.yes => l10n.yes,
                          AnnouncementRsvpStatus.no => l10n.no,
                          AnnouncementRsvpStatus.maybe => l10n.maybe,
                        },
                        if (r.status != AnnouncementRsvpStatus.no && r.guestCount > 0)
                          r.guestCount == 1 ? l10n.n1Person : l10n.peopleCount(r.guestCount),
                        if (r.attendingCeremony) _ceremonyLabel,
                        if (r.attendingReception) _receptionLabel,
                      ].join(' · '),
                      style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                    ),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }
}
