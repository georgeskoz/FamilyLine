/// Slurs, explicit sexual terms and threats that have no place in a family.
///
/// Deliberately short: ordinary swearing between relatives is theirs to judge,
/// and anything this misses can be reported and removed.
const _refused = [
  // Threats and encouraging self-harm
  r'kill\s+your\s*self',
  r'kys',
  r"(?:i['’]?ll|i\s+will|gonna|going\s+to)\s+(?:kill|rape|stab|shoot)\s+(?:you|u|her|him|them)",
  r'je\s+vais\s+te\s+(?:tuer|violer)',
  r'(?:suicide|tue)[\s-]+toi',
  // Hate
  r'n[i1]gg(?:er|a)s?',
  r'f[a@]gg?[o0]ts?',
  r'k[i1]kes?',
  r'ch[i1]nks?',
  r'sp[i1]cs?',
  r'tr[a@]nn(?:y|ies)',
  r'sand\s*n[i1]gg(?:er|a)s?',
  r'sales?\s+(?:arabes?|noirs?|juifs?|n[eè]gres?)',
  // Sexual content
  r'child\s*porn(?:ography)?',
  r'kiddie\s*porn',
  r'(?:send|show)\s+(?:me\s+)?nudes?',
  r'cum\s*shots?',
  r'blow\s*jobs?',
];

/// Dart's `\b` only knows ASCII letters, so accents need their own edges.
final _pattern = RegExp(
  '(?<![a-zà-ÿ0-9])(?:${_refused.join('|')})(?![a-zà-ÿ0-9])',
  caseSensitive: false,
);

bool isOffensiveText(String text) => _pattern.hasMatch(text);

/// Stops offensive [texts] before they are shared.
void refuseOffensiveText(Iterable<String> texts) {
  if (texts.any(isOffensiveText)) {
    throw Exception(
      'This has words that aren’t allowed on FamilyLine. Please change them and try again.',
    );
  }
}
