# FamilyLine — Claude Code Handoff Document

## Overview

FamilyLine is a private, invite-only family communication platform. This monorepo contains the consumer website and admin panel (Phase 1). The Flutter mobile app is planned for Phase 2.

## Architecture

```
familyline/
├── apps/
│   ├── web/          # Consumer PWA — family members (Next.js 16)
│   └── admin/        # Super-admin dashboard (Next.js 16 + shadcn/ui)
├── packages/
│   └── shared/       # Firebase init, TypeScript types, WebRTC hook
├── functions/             # Cloud Functions: ring phones, erase deleted accounts (own npm install)
├── site/                  # Public pages: privacy, terms, support, app download (Firebase Hosting)
├── firestore.rules        # Firestore security rules
├── database.rules.json    # RTDB WebRTC signaling rules
└── turbo.json             # Turborepo pipeline
```

All apps share a single Firebase project:
- **Auth** — phone/email (web), email/password (admin)
- **Firestore** — users, family groups, members, moments, call sessions, connect requests, private conversations, doorbell events
- **Realtime Database** — WebRTC signaling (offers, answers, ICE candidates)
- **Storage** — family moment voice/video clips

## Key Technical Decisions

1. **Turborepo + npm workspaces** — independent deployable apps with shared types and Firebase config.
2. **Next.js 16 App Router** (React 19, Turbopack, Node 20.9+) — server components for layouts, client components for Firebase/WebRTC interactivity.
3. **WebRTC via simple-peer** — signaling over Firebase RTDB at `/calls/{callId}/`.
4. **Call relay (TURN) from Cloudflare** — see "Connecting on any network". Without it, calls fall back to `stun:stun.l.google.com:19302`.
5. **Role-based admin access** — Firestore `users.role === 'super_admin'` gates admin panel access.
6. **Relationships** — people choose a specific one (`mother_in_law`), and lists group them by category (`in_law`). The list is in `packages/shared/src/relationships.ts` and the app's `family_member_model.dart`; a test keeps them equal. The broad ones from before (`parent`, `sibling`…) stay valid but are no longer offered.

## Shared Package (`@familyline/shared`)

| File | Purpose |
|------|---------|
| `firebaseConfig.ts` | Singleton Firebase app, exports `auth`, `db`, `rtdb`, `storage` |
| `types.ts` | All Firestore document interfaces |
| `groupCall.ts` | Connections between the people on a family call |
| `useWebRTC.ts` | React hook: `startCall`, `answerCall`, `endCall`, streams, status |
| `constants.ts` | Relationship labels, STUN servers, moment max duration |
| `hooks/useAuth.ts` | Auth state listener wrapper |
| `hooks/useFamilyGroups.ts` | Fetch user's family groups |

## Firestore Collections

| Collection | Key Fields |
|------------|------------|
| `users` | uid, displayName, phone, email, photoURL, role, acceptedTerms |
| `familyGroups` | name, adminUid, memberUids[], createdAt |
| `familyMembers` | groupId, uid, displayName, relationship |
| `moments` | groupId, senderUid, type, url, duration, createdAt |
| `callSessions` | groupId, callerUid, receiverUids[], type, status |
| `connectRequests` | fromGroupId, toGroupId, status |
| `conversations` | participantUids[], groupId, lastMessageText, lastMessageAt, unreadCounts |
| `conversations/{id}/messages` | senderUid, recipientUid, text, createdAt, read |
| `voipTokens` | {pushToken}: uid, environment (phones that ring; server-read only) |
| `phoneDirectory` | {+number}: uid, displayName (look up one number; can't be listed) |
| `doorbellEvents` | groupId, ringerUid, ringerName, createdAt, status |
| `announcements` | groupId, title, body, category, media[], pinned, originAnnouncementId, visibility (`everyone` = public, else family) |
| `adminLogs` | action, adminUid, targetId, timestamp |
| `reports` | type, targetId, reporterUid, personUid, reason, status (super admins read; anyone can send) |
| `appConfig` | notification templates, global settings |

## WebRTC Signaling Flow

```
Caller                          RTDB                           Receiver
  |-- write offer ------------> /calls/{id}/offer
  |                             |<-- read offer --------------|
  |                             |-- write answer ------------> /calls/{id}/answer
  |<-- read answer -------------|                              |
  |-- ICE candidates ---------> /calls/{id}/candidates/{uid} <-|-- ICE candidates
```

## Switching between voice and video

Signaling happens once per call, so every offer includes a video line even for a voice call. Turning a camera on or off only swaps the track on that line and writes `/calls/{id}/camera/{uid}`. A missing `camera` entry means an app from before this existed, which cannot show video in a voice call. Hanging up closes the screen first and cleans up behind it: waiting on Firestore or the camera left people stuck on a finished call.

## Calling the whole family

"Call everyone" goes down the list, and everyone who answers joins one conversation (Georges's choice). There is no media server: each phone connects to every other phone, so a call holds 8 people on voice and 4 on video (`maxOnVoiceCall` and `maxOnVideoCall`, also in the shared package). Each person still has their own `callSessions` document and `/calls/{id}/` with the caller, so ringing is the same as for any call and an older app can talk with the caller alone. The caller introduces people to each other at `/calls/{id}/people/{uid}`; the protocol is described in the app's `group_call.dart`, and the website's `groupCall.ts` must match it. The call ends for everyone when the caller hangs up.

## Quick replies: "Coming" and "Later"

For someone who can't type, for example while driving. "Coming" means "I can't right now, but I'll join or call you in a moment"; "Later" means "I'm not available now". The other person reads it at once and also gets it as a message, unless they share no family. `quick_reply.dart` in the app and `quickReply.ts` in the shared package must match, down to the exact message texts, which the app translates by comparing them.

**Doorbell:** "Coming" sets the event to `acknowledged`, which stops the bell for everyone. "Later" only adds the name and leaves it `ringing`, so others can still answer and older apps carry on.

**Calls:** a reply declines the call. It is written to `/calls/{id}/reply` just before the session ends, and the caller reads it there, because `callSessions` accepts no new fields. "Call everyone" shows it on the person's line and goes on to the next. Android's ringing screen has the two buttons. CallKit allows no extra buttons, so an iPhone shows a notification with them after declining; by then the caller only gets the message.

## Connecting on any network

Phones on mobile data often can't reach each other directly, so a relay carries the call. `getCallRelay` in `functions/` gives someone in a ringing or active call a 12-hour password for Cloudflare's relay; the Cloudflare token never leaves the server. The app (`call_relay.dart`) and website (`iceServers.ts`) ask while the microphone starts, wait at most 4 seconds, and call without a relay if there is none. A relay on one side is enough.

## Ringing a closed phone

A new `callSessions` document triggers `ringIncomingCall` in `functions/`, which sends a push to each of the receiver's `voipTokens`: an Apple VoIP push to iPhones, a data-only FCM message (`environment: 'android'`) to Android. Native code rings at once and never waits for Dart: `ios/Runner/CallKitManager.swift` must report every push to CallKit or iOS stops delivering them; `CallManager.kt` on Android shows a full-screen `IncomingCallActivity`. Both speak the same `familyline/callkit` channel, so `callkit_coordinator.dart` connects the call on either. It runs with the phone locked, when Flutter draws no frames, so it must not depend on widgets or Riverpod refreshes.

Until the project is on Blaze, the website's server does the same job: whoever starts a call asks `apps/web/src/app/api/calls/ring` (`ring_phones.dart`, `ringPhones.ts`), which runs the code in `functions/`. It needs `FIREBASE_SERVICE_ACCOUNT`, `APNS_AUTH_KEY` and `APNS_KEY_ID` in the website's Vercel settings, never with a `NEXT_PUBLIC_` name, and answers 503 without the first. `callSessions.ringSentAt` makes a call ring once, so both can be switched on.

On Android a push starts the one Flutter engine without a screen, and `MainActivity` later attaches to it. During any call `OngoingCallService` keeps the microphone on when the app is not on screen. Google Play asks for a declaration for full-screen notifications and for the phone-call and microphone services.

## Profile pictures

`photoURL` holds a web address, or a small JPEG as a `data:` address (80 KB at most) while online file storage doesn't exist or can't be reached. Saving tries Storage first (`profile_photo.dart`, `profilePhoto.ts`), so nothing changes when it is switched on. In the app, always show it with `profileImage()`. Never copy a `data:` picture into a chat, a link or the sign-in account: use `linkablePhoto()`, and read the picture from the family roster.

## Calling people outside the family

Any adult can call any other adult on FamilyLine whose number they know, free and with no request to accept. `phone_directory.dart` lists each adult under the number in their profile (`users.directoryNumber` names the entry that counts) and looks up only the number being dialled or the one contact opened; never send the contact list. Such a call has `groupId: ''` and a `receiverNumber`, which `firestore.rules` checks along with blocking and age. People under 18 only call and get calls within their families. Numbers are typed in, not verified, so screens say a caller is "Not in your family" and show the name as one the person chose. The app never places phone-plan calls (Georges wants it to work like WhatsApp): a number that isn't on FamilyLine gets an invite, and a failed lookup says it couldn't check. The website rings for these calls but can't make them.

## English and French

The app opens in French on a phone set to French and in English otherwise; Settings and the sign-in screen switch it. Every word a person sees goes in both `lib/l10n/app_en.arb` and `app_fr.arb` (Canadian French, "vous", no gendered guesses about people) and is used as `l10n.key`; `language_test.dart` fails if one is missing. `flutter pub get` writes the Dart files. The choice stays on the phone (`app_language.dart`), because native code rings with the app closed: Android words are in `res/values*/strings.xml`, iPhone words in `ios/Runner/*.lproj`. Text saved to Firestore stays English, and `savedChatText` translates it when shown. The website is English only. The terms, privacy, community rules and support pages in `site/` have French copies under the same names in `site/fr/`, which the app opens when it is in French: change both together, including the date.

## Welcome tour

Seven screens (`screens/welcome/`) greet someone new to the phone before sign-in, and Settings opens them again. `welcome_tour.dart` keeps a file on the phone once the tour is done or anyone signs in. The pictures are drawn in Flutter with real text, so both languages work; the sample people are AI-made. Screens 4, 5 and 7 mention photos, videos and voice messages: change them if those change.

## Running a family

Each family has one admin (`familyGroups.adminUid`). An admin who leaves must name a successor in the same write. If nobody else is left, the family gets `archived: true` and its invite code is deleted; nothing else is. Removing someone also replaces the invite code, because they know the old one. Code: `transferFamilyAdmin`, `removeFamilyMember` and `leaveFamilyGroup` in the app's `firestore_service.dart`; the same steps in `familyGroupActions.ts` for the website. Keep the two together.

## Reporting, blocking and deleting an account

Apple requires all three (guidelines 1.2 and 5.1.1(v)). Blocking is `users.blockedPeople`; the app and the website hide that person and `firestore.rules` refuses their calls and messages. Reports go to `reports` and are handled on the admin panel's Reports page; both promise a look within 24 hours. On the website, `components/Safety.tsx` holds the menu and the report form; it only works inside `AppShell`. `core/content_filter.dart` (`contentFilter.ts` on the website) refuses the worst words before they are saved. Deleting an account deletes the sign-in, and `eraseDeletedAccount` in `functions/` erases the rest, so deletion is only complete once functions are deployed. Any new collection that holds someone's data must be added to `functions/eraseAccount.js` and to `site/privacy.html`.

The app links to `https://familyline-51af8.web.app` for privacy, terms, support and invites (`/get`). Deploy hosting before a build with those links reaches people. Google sign-in is hidden on iPhone: it needs an iOS OAuth client, and Apple would then also require Sign in with Apple.

## Agreeing to the terms

Nobody uses the app or website without agreeing to the terms, the community rules and the privacy policy in `site/`. Sign-up has a box to tick, and `AppShell` (both the app's and the website's) shows the same box to anyone whose `users.acceptedTerms` is not the current version. After a change that matters, change the date on the page and both `termsVersion` in `core/constants.dart` and `TERMS_VERSION` in `packages/shared/src/constants.ts`, and deploy hosting before the app and website that link to it. Calls still ring for someone who hasn't agreed yet.

## Public news

The author of an announcement chooses who sees it. `visibility: 'everyone'` shows it to every adult on FamilyLine; anything else, or a missing field, means the family and the families linked to it. Answers to an invitation stay with the author's family. People under 18 can neither post to everyone nor read other families' public news, and `firestore.rules` enforces it. The list needs the `visibility` + `createdAt` index, so deploy `firestore`, not only its rules. The refused words are listed twice: `core/content_filter.dart` and `apps/web/src/lib/contentFilter.ts`.

## Environment Variables

Both apps require (see each app's `.env.example`):

```
NEXT_PUBLIC_FIREBASE_API_KEY=
NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN=
NEXT_PUBLIC_FIREBASE_PROJECT_ID=
NEXT_PUBLIC_FIREBASE_STORAGE_BUCKET=
NEXT_PUBLIC_FIREBASE_MESSAGING_SENDER_ID=
NEXT_PUBLIC_FIREBASE_APP_ID=
NEXT_PUBLIC_FIREBASE_DATABASE_URL=
```

## Phase 2 Roadmap

- [ ] Flutter mobile app (iOS + Android)
- [ ] Push notifications (FCM)
- [ ] Group calling (mesh or SFU via LiveKit)
- [ ] End-to-end encryption for calls
- [ ] App Store / Play Store submission

## Commands

```bash
npm install          # Install all workspace dependencies
npm run dev          # Start web (3000) and admin (3001) in parallel
npm run build        # Production build all apps
npm run lint         # ESLint across monorepo
npm run format       # Prettier format all files
```

## Deployment

- **Web**: Vercel or Firebase Hosting — set env vars, deploy `apps/web`
- **Admin**: Separate Vercel project or subdomain — deploy `apps/admin`
- **Firebase rules**: `firebase deploy --only firestore,database,storage --project familyline-51af8` (run `npm run test:rules` first; ship app builds before rules they depend on)
- **Public pages**: `firebase deploy --only hosting --project familyline-51af8`. When the app reaches the App Store, change the two links in `site/get.html`.
- **Functions** (ringing, call relay and account erasure): `firebase functions:secrets:set APNS_AUTH_KEY --data-file AuthKey_XXXX.p8`, `firebase functions:secrets:set TURN_KEY_API_TOKEN` (from the Cloudflare TURN key), then `firebase deploy --only functions --project familyline-51af8`, which asks for the Apple Key ID and the Cloudflare TURN key ID. Use a current Firebase CLI (15 or newer): 13 can't run functions v7. Needs the Blaze plan. Test with `npm test` in `functions/`.

- **Android test build**: the "Android test build" workflow builds the APK and opens it on an emulator. Sign the result with `apps/mobile/tool/sign_android.sh`; the key is never in this public repository. The application ID is `com.familyline.app`, the one registered in Firebase (the iPhone app is `com.ezetech.familyline`). Google Play fixes it at the first upload.

## Design Tokens

**Consumer web**: Navy `#1e3a5f`, warm white `#faf8f5`, accent coral `#e07a5f`, Inter font, 48px min touch targets.

**Admin panel**: Dark sidebar `#0f172a`, white content, shadcn/ui components, Lucide icons.
