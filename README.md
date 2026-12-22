# QUBIC ROGUEX

A gaming-focused messenger built for Free Fire squads. Chat, plan matches on the map, and stay connected with your team.

## Features

- Email and password login
- Inbox with one-to-one private chat
- General chat and Private tab for squad and group rooms
- Real-time messaging powered by Firebase
- Photo, camera, and video sharing
- @mentions with highlighted messages
- Emoji reactions, message editing, and unsend (delete for everyone)
- Announcement messages
- Clickable links in chat
- Player profile with Free Fire UID, rank, and squad role
- Online status
- Voice calls
- Push notifications
- Leaderboard
- In-app update check
- **Match Planner**
  - Admins publish map images, everyone picks a map from the list
  - Draw tools: Pen, Arrow, Rotation, Player rotation, Team rotation, Plane path, Circle, Shape, Angle, Text, Numbers, Position pin, Eraser, Undo
  - Elements: players (IGL, R1, R2, SNP, BMB), calls (Drop, Rotate, Hold, Alert), characters and items, and your own uploaded images
  - Pinch zoom, zoom buttons, and map panning

## Tech Stack

- Flutter (Android)
- Firebase Authentication
- Cloud Firestore
- GitHub Actions for automatic APK builds

## Download the App

1. Open the **Actions** tab of this repository
2. Click the latest successful (green) build
3. Download **QUBIC-ROGUEX-apk** from the Artifacts section
4. Extract the zip and install `app-release.apk` on your Android phone

## Roadmap

- [ ] Match Ready button
- [ ] Room code sharing
- [ ] Match schedule with RSVP
- [ ] Polls
- [ ] Planner character and item images
- [ ] Team logos in the planner
- [ ] Save custom planner elements permanently on the device

## Project Structure

| Path | Description |
|------|-------------|
| `lib/main.dart` | App entry, home tabs, inbox, and chat screens |
| `lib/login.dart` | Login and sign-up screen |
| `lib/profile.dart` | Your own profile |
| `lib/user_profile.dart` | Other players' profiles |
| `lib/squad.dart` | General chat and Private tab |
| `lib/groups.dart` | Group chats |
| `lib/planner.dart` | Match planner: map, drawing tools, and elements |
| `lib/leaderboard.dart` | Leaderboard and admin check |
| `lib/call.dart` | Voice calls |
| `lib/notify.dart` | Push notifications |
| `lib/upload.dart` | File uploads for chat |
| `lib/update.dart` | In-app update check |
| `assets/icon.png` | App logo and icon |
| `assets/logo.png` | App logo |
| `.github/workflows/build.yml` | APK build workflow |

## Setup Notes

The build workflow reads `google-services.json` from the repository root and generates the Firebase configuration automatically. Package name: `com.qubic.roguex`.

### Planner character and item images (optional)

The planner's **Characters and items** section shows lettered tiles until you add images. To use real images:

1. Create the folder `assets/elements/` and upload PNG files named `oscar.png`, `skyler.png`, `elvaro.png`, `vector.png`, `morse.png`, `kassie.png`, `launchpad.png`, `big_launchpad.png`, `pickup.png`, `enemy.png`, `arsenal.png`, `waggor.png`, and `vending.png`.
2. Add the folder to `pubspec.yaml`. Listing `assets/` alone does not include subfolders.

```yaml
flutter:
  assets:
    - assets/
    - assets/elements/
```

---

Built by the QUBIC ROGUEX squad.
