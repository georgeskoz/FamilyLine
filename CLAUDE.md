# FamilyLine — Claude Code Handoff Document

## Overview

FamilyLine is a private, invite-only family communication platform. This monorepo contains the consumer website and admin panel (Phase 1). The Flutter mobile app is planned for Phase 2.

## Architecture

```
familyline/
├── apps/
│   ├── web/          # Consumer PWA — family members (Next.js 14)
│   └── admin/        # Super-admin dashboard (Next.js 14 + shadcn/ui)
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
2. **Next.js 14 App Router** — server components for layouts, client components for Firebase/WebRTC interactivity.
3. **WebRTC via simple-peer** — signaling over Firebase RTDB at `/calls/{callId}/`.
4. **STUN only (Phase 1)** — `stun:stun.l.google.com:19302`. Add TURN servers for production reliability behind strict NATs.
5. **Role-based admin access** — Firestore `users.role === 'super_admin'` gates admin panel access.
6. **Relationship categories** — `parent | sibling | uncle_aunt | cousin | niece_nephew | in_law` for grouped contact lists.

## Shared Package (`@familyline/shared`)

| File | Purpose |
|------|---------|
| `firebaseConfig.ts` | Singleton Firebase app, exports `auth`, `db`, `rtdb`, `storage` |
| `types.ts` | All Firestore document interfaces |
| `useWebRTC.ts` | React hook: `startCall`, `answerCall`, `endCall`, streams, status |
| `constants.ts` | Relationship labels, STUN servers, moment max duration |
| `hooks/useAuth.ts` | Auth state listener wrapper |
| `hooks/useFamilyGroups.ts` | Fetch user's family groups |

## Firestore Collections

| Collection | Key Fields |
|------------|------------|
| `users` | uid, displayName, phone, email, photoURL, role |
| `familyGroups` | name, adminUid, memberUids[], createdAt |
| `familyMembers` | groupId, uid, displayName, relationship |
| `moments` | groupId, senderUid, type, url, duration, createdAt |
| `callSessions` | groupId, callerUid, receiverUids[], type, status |
| `connectRequests` | fromGroupId, toGroupId, status |
| `conversations` | participantUids[], groupId, lastMessageText, lastMessageAt, unreadCounts |
| `conversations/{id}/messages` | senderUid, recipientUid, text, createdAt, read |
| `voipTokens` | {pushToken}: uid, environment (phones that ring; server-read only) |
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

## Ringing a closed iPhone

A new `callSessions` document triggers `ringIncomingCall` in `functions/`, which sends an Apple VoIP push to each of the receiver's `voipTokens`. `ios/Runner/CallKitManager.swift` must report every push to CallKit at once, or iOS stops delivering them. `callkit_coordinator.dart` then connects the call. It runs with the phone locked, when Flutter draws no frames, so it must not depend on widgets or Riverpod refreshes.

## Ringing a closed Android phone

`ringIncomingCall` also sends a data-only Firebase message to `voipTokens` whose environment is `android`. `CallManager.kt` (in `apps/mobile/android/.../calls/`) rings, speaks the same `familyline/callkit` channel as the iPhone, and does Dart's job while the app is closed: it stops ringing when the caller gives up and saves a decline. `CallService.kt` keeps a call's microphone on in the background. Firebase is set up natively from `google-services.json`, not from `firebase_options.dart`, because all of this runs before Dart does.

## Android builds

The `Android` workflow builds the app and tries it on a simulated phone. Google Play needs its `.aab` signed with the upload key, which is kept out of this public repository: the workflow reads it from the secrets `ANDROID_UPLOAD_KEYSTORE_BASE64` and `ANDROID_UPLOAD_KEYSTORE_PASSWORD`, and a local build from `android/key.properties`.

## Running a family

Each family has one admin (`familyGroups.adminUid`). An admin who leaves must name a successor in the same write. If nobody else is left, the family gets `archived: true` and its invite code is deleted; nothing else is. Removing someone also replaces the invite code, because they know the old one. Code: `transferFamilyAdmin`, `removeFamilyMember` and `leaveFamilyGroup` in the app's `firestore_service.dart`; `familyGroupActions.ts` for the website, which cannot remove people.

## Reporting, blocking and deleting an account

Apple requires all three (guidelines 1.2 and 5.1.1(v)). Blocking is `users.blockedPeople`; the app hides that person and `firestore.rules` refuses their calls and messages. Reports go to `reports` and are handled on the admin panel's Reports page; the app promises a look within 24 hours. `core/content_filter.dart` refuses the worst words before they are saved. Deleting an account deletes the sign-in, and `eraseDeletedAccount` in `functions/` erases the rest, so deletion is only complete once functions are deployed. Any new collection that holds someone's data must be added to `functions/eraseAccount.js` and to `site/privacy.html`.

The app links to `https://familyline-51af8.web.app` for privacy, terms, support and invites (`/get`). Deploy hosting before a build with those links reaches people. Google sign-in is hidden on iPhone: it needs an iOS OAuth client, and Apple would then also require Sign in with Apple.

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
- [ ] TURN server for reliable international video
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
- **Functions** (ringing and account erasure): `firebase functions:secrets:set APNS_AUTH_KEY --data-file AuthKey_XXXX.p8`, then `firebase deploy --only functions --project familyline-51af8`, which asks for the Key ID. Needs the Blaze plan. Test with `npm test` in `functions/`.

## Design Tokens

**Consumer web**: Navy `#1e3a5f`, warm white `#faf8f5`, accent coral `#e07a5f`, Inter font, 48px min touch targets.

**Admin panel**: Dark sidebar `#0f172a`, white content, shadcn/ui components, Lucide icons.
