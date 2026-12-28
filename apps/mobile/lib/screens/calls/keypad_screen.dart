import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../models/call_session_model.dart';
import '../../providers/contacts_provider.dart';
import '../../providers/groups_provider.dart';
import '../../providers/members_provider.dart';
import '../../services/phone_contacts.dart';
import '../dashboard/widgets/member_actions.dart';
import 'contact_sheet.dart';

const _keys = [
  ('1', ''), ('2', 'ABC'), ('3', 'DEF'), //
  ('4', 'GHI'), ('5', 'JKL'), ('6', 'MNO'),
  ('7', 'PQRS'), ('8', 'TUV'), ('9', 'WXYZ'),
  ('*', ''), ('0', '+'), ('#', ''),
];

/// Dials any number. A relative's number rings them on FamilyLine; any other
/// can be called with the phone's own Phone app or texted an invite.
class KeypadScreen extends ConsumerStatefulWidget {
  const KeypadScreen({super.key});

  @override
  ConsumerState<KeypadScreen> createState() => _KeypadScreenState();
}

class _KeypadScreenState extends ConsumerState<KeypadScreen> {
  String _number = '';

  void _type(String key) {
    HapticFeedback.lightImpact();
    if (_number.length < 24) setState(() => _number += key);
  }

  void _delete() => setState(() => _number = _number.substring(0, _number.length - 1));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Keypad')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                children: [
                  _display(),
                  for (var row = 0; row < 4; row++)
                    Row(
                      children: [
                        for (final (key, letters) in _keys.sublist(row * 3, row * 3 + 3))
                          Expanded(
                            child: _Key(
                              label: key,
                              letters: letters,
                              onTap: () => _type(key),
                              onLongPress: key == '0' ? () => _type('+') : null,
                            ),
                          ),
                      ],
                    ),
                  const SizedBox(height: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 160),
                    child: _actions(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _display() {
    return SizedBox(
      height: 64,
      child: Row(
        children: [
          const SizedBox(width: 48),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                _number.isEmpty ? 'Type a number' : _number,
                style: TextStyle(
                  fontSize: _number.isEmpty ? 20 : 34,
                  fontWeight: FontWeight.w600,
                  color: _number.isEmpty ? AppColors.textSecondary : AppColors.textPrimary,
                ),
              ),
            ),
          ),
          SizedBox(
            width: 48,
            child: _number.isEmpty
                ? null
                : GestureDetector(
                    onLongPress: () => setState(() => _number = ''),
                    child: IconButton(
                      onPressed: _delete,
                      icon: const Icon(Icons.backspace_outlined, semanticLabel: 'Delete'),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _actions() {
    if (_number.length < 3) return const SizedBox.shrink();
    final typed = PhoneContact(name: '', numbers: [_number]);
    final relative = findRelative(typed, ref.watch(relativesProvider));

    if (relative != null) {
      return _stack([
        _note('${relative.displayName} is on FamilyLine, so this call is free.'),
        ElevatedButton.icon(
          onPressed: () => callMember(context, relative, CallType.voice),
          icon: const Icon(Icons.phone),
          label: Text('Call ${relative.displayName}'),
        ),
        OutlinedButton.icon(
          onPressed: () => callMember(context, relative, CallType.video),
          icon: const Icon(Icons.videocam),
          label: const Text('Video call'),
        ),
      ]);
    }

    var who = 'This number';
    for (final (:contact, relative: _) in ref.watch(contactEntriesProvider)) {
      if (contact.name.isNotEmpty &&
          contact.numbers.any((number) => isSamePhone(number, _number))) {
        who = contact.name;
        break;
      }
    }
    return _stack([
      _note('$who isn’t in your family on FamilyLine. Call with your phone plan, or text them '
          'the download link${ref.watch(selectedGroupProvider) == null ? '' : ' and your family code'}.'),
      ReachOutButtons(number: _number),
    ]);
  }

  Widget _note(String text) => Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(color: AppColors.textSecondary),
      );

  Widget _stack(List<Widget> children) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final child in children) ...[child, const SizedBox(height: 8)],
        ],
      );
}

class _Key extends StatelessWidget {
  const _Key({
    required this.label,
    required this.letters,
    required this.onTap,
    this.onLongPress,
  });

  final String label;
  final String letters;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(5),
      child: Material(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(16),
          child: SizedBox(
            height: 62,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                children: [
                  Text(
                    label,
                    style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w600),
                  ),
                  if (letters.isNotEmpty)
                    ExcludeSemantics(
                      child: Text(
                        letters,
                        style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
