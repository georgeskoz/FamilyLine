// The same list as the app's `core/content_filter.dart`. Keep the two together.
const REFUSED = [
  'kill\\s+your\\s*self',
  'kys',
  "(?:i['’]?ll|i\\s+will|gonna|going\\s+to)\\s+(?:kill|rape|stab|shoot)\\s+(?:you|u|her|him|them)",
  'je\\s+vais\\s+te\\s+(?:tuer|violer)',
  '(?:suicide|tue)[\\s-]+toi',
  'n[i1]gg(?:er|a)s?',
  'f[a@]gg?[o0]ts?',
  'k[i1]kes?',
  'ch[i1]nks?',
  'sp[i1]cs?',
  'tr[a@]nn(?:y|ies)',
  'sand\\s*n[i1]gg(?:er|a)s?',
  'sales?\\s+(?:arabes?|noirs?|juifs?|n[eè]gres?)',
  'child\\s*porn(?:ography)?',
  'kiddie\\s*porn',
  '(?:send|show)\\s+(?:me\\s+)?nudes?',
  'cum\\s*shots?',
  'blow\\s*jobs?',
];

// Accented letters need their own edges, because `\b` only knows ASCII. The
// leading edge is matched, not looked behind, for older versions of Safari.
const PATTERN = new RegExp(`(?:^|[^a-zà-ÿ0-9])(?:${REFUSED.join('|')})(?![a-zà-ÿ0-9])`, 'i');

/** Stops offensive `texts` before they are shared. */
export function refuseOffensiveText(...texts: unknown[]): void {
  if (texts.some((text) => typeof text === 'string' && PATTERN.test(text))) {
    throw new Error(
      'This has words that aren’t allowed on FamilyLine. Please change them and try again.'
    );
  }
}
