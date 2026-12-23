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
| `doorbellEvents` | groupId, ringerUid, ringerName, createdAt, status |
| `announcements` | groupId, title, body, category, media[], pinned, originAnnouncementId |
| `adminLogs` | action, adminUid, targetId, timestamp |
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
- **Firebase rules**: `firebase deploy --only firestore:rules,database,storage --project familyline-51af8` (run `npm run test:rules` first; ship app builds before rules they depend on)

## Design Tokens

**Consumer web**: Navy `#1e3a5f`, warm white `#faf8f5`, accent coral `#e07a5f`, Inter font, 48px min touch targets.

**Admin panel**: Dark sidebar `#0f172a`, white content, shadcn/ui components, Lucide icons.
