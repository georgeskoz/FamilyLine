# FamilyLine Admin Panel

Super-admin dashboard for managing the FamilyLine platform.

## Setup

1. Copy environment variables:
   ```bash
   cp .env.example .env.local
   ```
2. Fill in Firebase credentials (same project as the consumer web app).
3. Create a super-admin user in Firestore:
   ```json
   // users/{uid}
   { "role": "super_admin", "displayName": "Admin", "email": "...", ... }
   ```
4. Enable **Email/Password** auth in Firebase for admin login.
5. From the monorepo root:
   ```bash
   npm install
   npm run dev
   ```
6. Open [http://localhost:3001](http://localhost:3001).

## Pages

| Route | Description |
|-------|-------------|
| `/login` | Admin authentication |
| `/` | Dashboard stats |
| `/groups` | Family group management |
| `/users` | User management |
| `/connections` | Connect Families requests |
| `/moments` | Content moderation |
| `/analytics` | Call usage charts |
| `/settings` | Global app config |
| `/logs` | Admin action log |

## Deployment

Deploy separately from the consumer site (recommended: admin.yourdomain.com). Restrict access via Firebase Auth custom claims or Firestore role checks.
