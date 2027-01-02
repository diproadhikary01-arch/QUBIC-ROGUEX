<div align="center">

<img src="assets/icon.png" width="140" alt="QUBIC ROGUEX logo">

# QUBIC ROGUEX

### ⚡ Together We Rise ⚡

**A gaming-focused messenger built for Free Fire squads.**<br>
Chat, plan matches on the map, and stay connected with your team.

[![Build APK](https://github.com/diproadhikary01-arch/QUBIC-ROGUEX/actions/workflows/build.yml/badge.svg)](https://github.com/diproadhikary01-arch/QUBIC-ROGUEX/actions/workflows/build.yml)
![Platform](https://img.shields.io/badge/Platform-Android-1E90FF?logo=android&logoColor=white)
![Flutter](https://img.shields.io/badge/Flutter-1E90FF?logo=flutter&logoColor=white)
![Firebase](https://img.shields.io/badge/Firebase-1E90FF?logo=firebase&logoColor=white)

[![Download APK](https://img.shields.io/badge/⬇_DOWNLOAD_APK-0050E6?style=for-the-badge)](https://github.com/diproadhikary01-arch/QUBIC-ROGUEX/releases/latest)

[Features](#-features) • [Download](#-download) • [Tech Stack](#-tech-stack) • [Roadmap](#-roadmap) • [Setup](#-setup-notes)

</div>

---

## ✨ Features

| | |
|---|---|
| 🔐 **Secure Login** | Email and password, Continue with Google, and 6 digit email code for Forgot and Change Password |
| 💬 **Messaging** | Private, General, and locked group chats in real time, with last message preview and unread badges |
| 🎙️ **Media** | Photo, camera, video, and voice messages; listen to a voice message before sending it |
| ↩️ **Chat Tools** | @mentions, swipe to reply, pins, typing status, seen pictures at each reader's last message, reactions with any emoji, forward to players and groups, edit, unsend, clickable links, and saved message drafts |
| 🏷️ **Chat Details** | Per chat nicknames, timed mute, media, pinned message and search, also for General Chat |
| 📅 **Squad Planning** | Match schedule with RSVP, polls, and tournament announcements |
| ⏰ **Match Alarm** | Private group matches ring at match time with a spoken "Match time" alert |
| 🏅 **Profiles** | Free Fire UID, squad role, badges (also beside names in chat), active status, and Help and About that open in place |
| 🛡️ **Staff Control** | Owner and Admins manage maps, leaderboard, announcements, badges and player details; only the Owner changes roles and deletes accounts |
| 🗂️ **Player Details** | A private form visible only to the player, the Owner, and Admins |
| 🔔 **Notifications** | Push alerts with sound, even when the app is closed, plus new version alerts; mute a chat for 15 minutes, 1, 8 or 24 hours, or until turned off |
| 🔄 **Updates** | Check, download, and install inside the app |
| 📞 **Calls** | Voice and video calls in private, group, and General chats, with a ringing alert when the app is in the background, plus Discord voice links |
| 🖥️ **In Call** | Turn the camera on during a voice call, share your screen, keep talking outside the app, and Mute, Deafen or Hang up from the notification bar |
| 🏆 **Leaderboard** | Booyah count, match by match results, and every player shown equally with no ranks |

## 🗺️ Match Planner

- **Maps:** Admins publish map images, everyone picks from the list
- **Draw:** Pen, Arrow, Rotation, Player rotation, Team rotation, Plane path, Circle, Shape, Angle, Text, Numbers, Position pin, Eraser, Undo
- **Elements:** Players (IGL, R1, R2, SNP, BMB), calls (Drop, Rotate, Hold, Alert), characters, items, and your own images
- **Navigate:** Pinch zoom, zoom buttons, and map panning

## 📲 Download

1. Open the [**latest release**](https://github.com/diproadhikary01-arch/QUBIC-ROGUEX/releases/latest)
2. Download `QUBIC-ROGUEX.apk`
3. Install it on your Android phone
4. Allow notifications and the microphone

> **Match alarm:** open the app once after a match is added so your phone can set the alarm. If your phone's battery saver blocks it, set this app to **No restrictions**.

## 🧰 Tech Stack

| Layer | Technology |
|---|---|
| App | Flutter (Android) |
| Login | Firebase Authentication |
| Database | Cloud Firestore |
| Calls | Agora |
| Push | Firebase Cloud Messaging |
| Server | Cloudflare Workers |
| Email | Brevo |
| Files | Cloudinary |
| Builds | GitHub Actions |

## 🚀 Roadmap

- [x] Continue with Google login
- [ ] Match Ready button
- [ ] Room code sharing
- [x] Match schedule with RSVP
- [x] Polls
- [x] Voice and video calls with screen sharing
- [x] Match alarm for private groups
- [x] Planner character and item images
- [ ] Team logos in the planner
- [ ] Save custom planner elements permanently on the device

## 📁 Project Structure

<details>
<summary><b>Show all files</b></summary>

| Path | Description |
|------|-------------|
| `lib/main.dart` | App entry and chat screens |
| `lib/inbox.dart` | Home tabs, inbox, and bottom bar badges |
| `lib/inbox_feed.dart` | Chat ordering and unread counts |
| `lib/login.dart` | Login and sign-up screen |
| `lib/reset.dart` | Password reset with email code |
| `lib/profile.dart` | Your own profile |
| `lib/user_profile.dart` | Other players' profiles |
| `lib/player_details.dart` | Private player details form and staff view |
| `lib/staff.dart` | Staff roles and badges |
| `lib/badges.dart` | Profile badges |
| `lib/squad.dart` | Last active status and tournament announcements |
| `lib/groups.dart` | General chat, Private tab, and group chats |
| `lib/chat_extras.dart` | Reply, pin, typing, and seen |
| `lib/message_menu.dart` | Long press menu, emoji reactions and forward |
| `lib/nickname.dart` | Per chat nicknames |
| `lib/voice.dart` | Voice messages |
| `lib/drafts.dart` | Saved unsent messages |
| `lib/schedule.dart` | Match schedule |
| `lib/alarms.dart` | Match time alarm |
| `lib/poll.dart` | Polls |
| `lib/planner.dart` | Match planner: map, drawing tools, and elements |
| `lib/element_images.dart` | Built-in pictures for the planner's characters and items |
| `lib/leaderboard.dart` | Leaderboard and owner check |
| `lib/chat_info.dart` | Chat details, mute, media and search |
| `lib/call.dart` | Voice and video calls |
| `lib/chat_bg.dart` | Animated chat background |
| `lib/notify.dart` | Push notifications |
| `lib/upload.dart` | File uploads for chat |
| `lib/update.dart` | In-app update check |
| `server/worker.js` | Cloudflare Worker: push notifications, reset codes and call tokens |
| `server/wrangler.toml` | Cloudflare Worker configuration |
| `assets/icon.png` | App logo and icon |
| `assets/logo.png` | App logo |
| `assets/google.png` | Google logo on the sign-in button |
| `assets/msg_sound.wav` | Message notification sound |
| `assets/match_time.wav` | Match alarm voice |
| `.github/workflows/build.yml` | APK build and update notification workflow |

</details>

## 📦 Releasing an Update

Every push to `main` builds a new APK release. A notification is sent to players only when you ask for it:

- Add `[notify]` to the commit message, or
- Open **Actions**, choose **Build APK**, press **Run workflow**, and tick the notify box

Players receive it after they have installed a version with this feature and opened the app once.

## ⚙️ Setup Notes

The build workflow reads `google-services.json` from the repository root and generates the Firebase configuration automatically. Package name: `com.qubic.roguex`.

The build workflow also needs these GitHub repository secrets (**Settings → Secrets and variables → Actions**):

| Secret | Value |
|--------|-------|
| `FIREBASE_SERVICE_ACCOUNT` | Firebase service account JSON, used to send update notifications |
| `KEYSTORE_PASSWORD` | Password that encrypts the signing key |

**Signing key:** after the first build with `KEYSTORE_PASSWORD` set, download the `signing-key-backup` artifact and add `signing.keystore.enc` to the repository root. Keep another copy and the password safe. Without the same key, updates cannot install over the old app.

The Cloudflare Worker in `server/` needs these secrets, set only in the Cloudflare dashboard:

| Secret | Value |
|--------|-------|
| `SERVICE_ACCOUNT` | Firebase service account JSON |
| `BREVO_KEY` | Brevo API key with Transactional email access |
| `MAIL_FROM` | Sender address verified in Brevo |
| `AGORA_APP_ID` | Agora App ID for voice and video calls |
| `AGORA_APP_CERTIFICATE` | Agora primary certificate, used to sign call tokens |

**Never commit a key or secret to this repository.** Brevo API keys expire, so replace `BREVO_KEY` if reset emails stop.

The Worker URL is set in `lib/notify.dart` and `lib/reset.dart`.

The planner's character and item pictures are stored inside `lib/element_images.dart`, so no extra asset folder or `pubspec.yaml` change is needed.

---

<div align="center">

**Q U B I C&nbsp;&nbsp;&nbsp;R O G U E X**

*Built by the QUBIC ROGUEX*

</div>
