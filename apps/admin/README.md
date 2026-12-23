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

| Route          | Menu name        | What it does                                   |
| -------------- | ---------------- | ---------------------------------------------- |
| `/login`       |                  | Sign in, forgot password                       |
| `/`            | Home             | What needs attention, totals, recent actions   |
| `/groups`      | Families         | See people, archive, restore, delete           |
| `/users`       | People           | Add, pause, remove, restore                    |
| `/minors`      | Children waiting | Approve or decline, past decisions             |
| `/connections` | Linked families  | Link, decline, unlink                          |
| `/moderation`  | Flagged content  | Keep or delete flagged moments and album items |
| `/moments`     | Photos and posts | Moments, albums and family news                |
| `/analytics`   | Activity         | Last 30 days                                   |
| `/logs`        | History          | Admin actions, "Call everyone" calls           |
| `/settings`    | Settings         | Age limit for children                         |

## What the destructive actions do

- **Remove a person** takes them out of every family and suspends the account. Their profile, posts and sign-in are kept, so it can be restored. If they run a family, someone else must take it over; a family with nobody else is archived.
- **Delete a family** is only offered for archived families and cannot be undone. It deletes the family, its invite code, moments, albums, family news, doorbell events, pending requests and stored files. Accounts, private chats and call history stay.
- **Unlink** takes each family's people off the other's roster. Nothing shared is deleted.

Pausing and removing only lock people out where the Firestore rules in this repository are deployed.

## Tests

`npm test --workspace @familyline/admin` checks who leaves a roster when families are unlinked.

## Deployment

Deploy separately from the consumer site (recommended: admin.yourdomain.com). Restrict access via Firebase Auth custom claims or Firestore role checks.
