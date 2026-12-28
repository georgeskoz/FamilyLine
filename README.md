# FamilyLine

Private family communication platform — consumer website, admin panel, iOS app, and shared Firebase backend.

## Structure

```
familyline/
├── apps/
│   ├── web/          # Consumer website (Next.js 14) — port 3000
│   ├── admin/        # Admin panel (Next.js 14) — port 3001
│   └── mobile/       # Flutter iOS app (FamilyLine)
├── packages/
│   └── shared/       # Firebase config, types, WebRTC hook
├── firestore.rules        # Firestore security rules
├── database.rules.json    # RTDB WebRTC signaling rules
├── CLAUDE.md              # Architecture handoff document
└── turbo.json             # Turborepo pipeline
```

## Quick Start

1. **Install dependencies**
   ```bash
   npm install
   ```

2. **Configure Firebase**
   - Create a Firebase project at [console.firebase.google.com](https://console.firebase.google.com)
   - Enable Auth (Email/Password + Phone), Firestore, Realtime Database, and Storage
   - Storage needs the Blaze (pay-as-you-go) plan. Create the default bucket in `us-central1`, `us-east1` or `us-west1`, the only regions with free usage, then deploy `storage.rules`
   - Copy env vars into both apps:
     ```bash
     cp apps/web/.env.example apps/web/.env.local
     cp apps/admin/.env.example apps/admin/.env.local
     ```

3. **Test and deploy the Firestore, Realtime Database and Storage rules**
   ```bash
   npm run test:rules
   firebase deploy --only firestore:rules,database,storage --project familyline-51af8
   ```

4. **Create a super-admin user**
   - Register via the consumer web app or Firebase Console
   - Set `role: "super_admin"` on their Firestore user document

5. **Start development**
   ```bash
   npm run dev
   ```
   - Consumer site: [http://localhost:3000](http://localhost:3000)
   - Admin panel: [http://localhost:3001](http://localhost:3001)

   Verify both are up:
   ```bash
   npm run dev:check
   ```

### Troubleshooting

| Browser error | Meaning | Fix |
|---------------|---------|-----|
| **-101 / -102** | Dev server not running (connection refused) | Run `npm run dev` and wait for `Ready` in the terminal |
| **EADDRINUSE** | Port 3000 or 3001 already in use | Run `npm run dev` again — `predev` frees stuck ports automatically |

If the page still won't load, stop all terminals running the app, then:
```powershell
npm run dev
```
Wait until you see `✓ Ready` for both web and admin before opening the browser.

## Scripts

| Command | Description |
|---------|-------------|
| `npm run dev` | Start all apps in parallel |
| `npm run build` | Production build all packages and apps |
| `npm run lint` | ESLint across the monorepo |
| `npm run test:rules` | Test the Firebase security rules in local emulators (needs Java 11+) |
| `npm run format` | Prettier format all files |

## Tech Stack

- **Monorepo**: Turborepo + npm workspaces
- **Frontend**: Next.js 14 (App Router), Tailwind CSS, TypeScript
- **Mobile**: Flutter (iOS), Riverpod, GoRouter, Firebase
- **Backend**: Firebase v10 (Auth, Firestore, RTDB, Storage)
- **Calling**: WebRTC via simple-peer / flutter_webrtc with Firebase RTDB signaling
- **Admin UI**: shadcn/ui-style components + Recharts

## Documentation

- [CLAUDE.md](./CLAUDE.md) — Full architecture and Phase 2 roadmap
- [apps/web/README.md](./apps/web/README.md) — Consumer website setup
- [apps/admin/README.md](./apps/admin/README.md) — Admin panel setup
- [apps/mobile/README.md](./apps/mobile/README.md) — Flutter iOS app setup
