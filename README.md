# QUBIC ROGUEX

A gaming-focused messenger built for Free Fire squads. Chat, coordinate, and stay connected with your team.

## Features

- Email and password login
- Inbox with one-to-one chat
- Squad Room for group chat
- Player profile with Free Fire UID, rank, and squad role
- Real-time messaging powered by Firebase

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
- [ ] Online and in-game status
- [ ] Voice and video calls
- [ ] Leaderboard and weekly rankings
- [ ] Match schedule with RSVP
- [ ] Polls
- [ ] Push notifications

## Project Structure

| Path | Description |
|------|-------------|
| `lib/main.dart` | App entry, inbox, chat, and profile screens |
| `lib/login.dart` | Login and sign-up screen |
| `assets/icon.png` | App logo and icon |
| `.github/workflows/build.yml` | APK build workflow |

## Setup Notes

The build workflow reads `google-services.json` from the repository root and generates the Firebase configuration automatically. Package name: `com.qubic.roguex`.

---

Built by the QUBIC ROGUEX squad.
