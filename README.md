# QUBIC ROGUEX

A gaming-focused messenger built for Free Fire squads. Chat, plan matches on the map, and stay connected with your team.

## Features

- Email and password login, plus Continue with Google
- Forgot password and Change Password with a 6 digit email code, inside the app
- Inbox with one-to-one private chat, last message preview, and time
- Unread badges on chats and on the Inbox, General, and Private tabs
- General chat for everyone and a Private tab for locked groups
- Real-time messaging powered by Firebase
- Photo, camera, video, and voice message sharing
- @mentions, swipe to reply, pinned messages, typing and seen status
- Emoji reactions, message editing, and unsend (delete for everyone)
- Tournament announcements and clickable links
- Match schedule with RSVP, and polls
- Player profile with Free Fire UID, squad role, and badges
- Owner and Admin staff roles; the Owner can delete player accounts
- **Player Details**: a private form visible only to the player, the Owner, and Admins
- "Active now" and "Active 5 min / 3 h / 2 d ago" status
- Voice calls and Discord voice channel links
- Push notifications with sound, including when the app is closed
- Leaderboard
- In-app update check, download, and install
- Update notification to every player when a new version is released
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
- Cloudflare Workers (push notifications and password reset codes)
- Brevo (reset code emails)
- Cloudinary (file uploads)
- GitHub Actions for automatic APK builds

## Download the App

1. Open the **Releases** section of this repository
2. Open the latest release
3. Download `app-release.apk`
4. Install it on your Android phone and allow notifications

## Roadmap

- [x] Continue with Google login
- [ ] Match Ready button
- [ ] Room code sharing
- [x] Match schedule with RSVP
- [x] Polls
- [x] Planner character and item images
- [ ] Team logos in the planner
- [ ] Save custom planner elements permanently on the device

## Project Structure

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
| `lib/voice.dart` | Voice messages |
| `lib/schedule.dart` | Match schedule |
| `lib/poll.dart` | Polls |
| `lib/planner.dart` | Match planner: map, drawing tools, and elements |
| `lib/element_images.dart` | Built-in pictures for the planner's characters and items |
| `lib/leaderboard.dart` | Leaderboard and admin check |
| `lib/call.dart` | Voice calls |
| `lib/chat_bg.dart` | Animated chat background |
| `lib/notify.dart` | Push notifications |
| `lib/upload.dart` | File uploads for chat |
| `lib/update.dart` | In-app update check |
| `server/worker.js` | Cloudflare Worker: push notifications and reset codes |
| `server/wrangler.toml` | Cloudflare Worker configuration |
| `assets/icon.png` | App logo and icon |
| `assets/logo.png` | App logo |
| `.github/workflows/build.yml` | APK build and update notification workflow |

## Releasing an Update

Every push to `main` builds a new APK release. A notification is sent to players only when you ask for it:

- Add `[notify]` to the commit message, or
- Open **Actions**, choose **Build APK**, press **Run workflow**, and tick the notify box

Players receive it after they have installed a version with this feature and opened the app once.

## Setup Notes

The build workflow reads `google-services.json` from the repository root and generates the Firebase configuration automatically. Package name: `com.qubic.roguex`.

The build workflow also needs these GitHub repository secrets (**Settings → Secrets and variables → Actions**):

| Secret | Value |
|--------|-------|
| `AGORA_APP_ID` | Agora App ID for voice calls |
| `FIREBASE_SERVICE_ACCOUNT` | Firebase service account JSON, used to send update notifications |

The Cloudflare Worker in `server/` needs these secrets, set only in the Cloudflare dashboard:

| Secret | Value |
|--------|-------|
| `SERVICE_ACCOUNT` | Firebase service account JSON |
| `BREVO_KEY` | Brevo API key with Transactional email access |
| `MAIL_FROM` | Sender address verified in Brevo |

**Never commit a key or secret to this repository.** Brevo API keys expire, so replace `BREVO_KEY` if reset emails stop.

The Worker URL is set in `lib/notify.dart` and `lib/reset.dart`.

The planner's character and item pictures are stored inside `lib/element_images.dart`, so no extra asset folder or `pubspec.yaml` change is needed.

---

Built by the QUBIC ROGUEX squad.
