# FamilyLine Consumer Website

The family-facing web app for FamilyLine — voice/video calls, family moments, and grouped contacts.

## Setup

1. Copy environment variables:
   ```bash
   cp .env.example .env.local
   ```
2. Fill in your Firebase project credentials from the [Firebase Console](https://console.firebase.google.com).
3. Enable **Phone** and **Email/Password** authentication in Firebase Auth.
4. Deploy `firestore.rules` and `database.rules.json` from the repo root (`firebase deploy --only firestore:rules,database --project familyline-51af8`).
5. From the monorepo root:
   ```bash
   npm install
   npm run dev
   ```
6. Open [http://localhost:3000](http://localhost:3000).

## Features

- Phone or email login
- Switch between family groups
- Grouped contact list by relationship
- One-tap group and private calls (WebRTC)
- Family Moments (30-second voice/video clips)
- Call history
- Connect Families requests
- PWA-ready responsive layout

## Scripts

| Command | Description |
|---------|-------------|
| `npm run dev` | Start dev server on port 3000 |
| `npm run build` | Production build |
| `npm run start` | Start production server |
| `npm run lint` | Run ESLint |

## Deployment

Deploy to Vercel or Firebase Hosting. Set all `NEXT_PUBLIC_FIREBASE_*` environment variables in your hosting dashboard.
