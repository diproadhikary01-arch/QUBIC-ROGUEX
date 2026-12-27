# QUBIC ROGUEX

A gaming-focused messenger built for Free Fire squads. Chat, plan matches on the map, and stay connected with your team.

## Features

- Email and password login
- Inbox with one-to-one private chat
- General chat for everyone and a Private tab for locked groups
- Real-time messaging powered by Firebase
- Photo, camera, and video sharing
- @mentions with highlighted messages
- Emoji reactions, message editing, and unsend (delete for everyone)
- Tournament announcements
- Clickable links in chat
- Player profile with Free Fire UID and squad role
- Owner and Admin staff roles
- **Player Details**: a private form visible only to the player, the Owner, and Admins
- "Active now" and "Active 5 min / 3 h / 2 d ago" status
- Voice calls and Discord voice channel links
- Push notifications with sound, including when the app is closed
- Leaderboard
- In-app update check
- **Match Planner**
  - Admins publish map images, everyone picks a map from the list
  - Draw tools: Pen, Arrow, Rotation, Player rotation, Team rotation, Plane path, Circle, Shape, Angle, Text, Numbers, Position pin, Eraser, Undo
  - Elements: players (IGL, R1, R2, SNP, BMB), calls (Drop, Rotate, Hold, Alert), characters and items with pictures, and your own uploaded images
  - Pinch zoom around your fingers, zoom buttons, and map panning

## Tech Stack

- Flutter (Android)
- Firebase Authentication
- Cloud Firestore
- Firebase Cloud Messaging
- Cloudflare Workers (sends push notifications)
- GitHub Actions for automatic APK builds

## Download the App

1. Open the **Releases** section of this repository
2. Open the latest release
3. Download `app-release.apk`
4. Install it on your Android phone and allow notifications

## Roadmap

- [ ] Continue with Google login
- [ ] Match Ready button
- [ ] Room code sharing
- [ ] Match schedule with RSVP
- [ ] Polls
- [x] Planner character and item images
- [ ] Team logos in the planner
- [ ] Save custom planner elements permanently on the device

## Project Structure

| Path | Description |
|------|-------------|
| `lib/main.dart` | App entry, home tabs, inbox, and chat screens |
| `lib/login.dart` | Login and sign-up screen |
| `lib/profile.dart` | Your own profile |
| `lib/user_profile.dart` | Other players' profiles |
| `lib/player_details.dart` | Private player details form and staff view |
| `lib/staff.dart` | Staff roles and badges |
| `lib/squad.dart` | Last active status and tournament announcements |
| `lib/groups.dart` | General chat, Private tab, and group chats |
| `lib/planner.dart` | Match planner: map, drawing tools, and elements |
| `lib/element_images.dart` | Built-in pictures for the planner's characters and items |
| `lib/leaderboard.dart` | Leaderboard and admin check |
| `lib/call.dart` | Voice calls |
| `lib/chat_bg.dart` | Animated chat background |
| `lib/notify.dart` | Push notifications |
| `lib/upload.dart` | File uploads for chat |
| `lib/update.dart` | In-app update check |
| `server/worker.js` | Cloudflare Worker that sends push notifications |
| `server/wrangler.toml` | Cloudflare Worker configuration |
| `assets/icon.png` | App logo and icon |
| `assets/logo.png` | App logo |
| `.github/workflows/build.yml` | APK build workflow |

## Setup Notes

The build workflow reads `google-services.json` from the repository root and generates the Firebase configuration automatically. Package name: `com.qubic.roguex`.

Push notifications need the Cloudflare Worker in `server/`. It is deployed from this repository and reads a secret named `SERVICE_ACCOUNT` that holds the Firebase service account JSON. Set it only in the Cloudflare dashboard. **Never commit a service account key to this repository.**

The Worker URL is set in `lib/notify.dart`.

The planner's character and item pictures are stored inside `lib/element_images.dart`, so no extra asset folder or `pubspec.yaml` change is needed.

---

Built by the QUBIC ROGUEX squad.
