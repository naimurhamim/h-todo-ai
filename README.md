<div align="center">
  <a href="https://aitodo.naimurrashid.dev">
    <img src="docs/assets/social-preview.png" alt="H-TODO AI Banner" width="100%" />
  </a>

  <br /><br />

  <p>
    <strong>An offline-first Flutter Android task planner with BYOK AI scheduling in English, Bengali, and Banglish.</strong>
  </p>

  <p>
    <a href="https://github.com/naimurhamim/h-todo-ai/releases/latest">
      <img src="https://img.shields.io/github/v/release/naimurhamim/h-todo-ai?style=flat-square&color=EA6A15" alt="Latest Release" />
    </a>
    <a href="https://github.com/naimurhamim/h-todo-ai/stargazers">
      <img src="https://img.shields.io/github/stars/naimurhamim/h-todo-ai?style=flat-square" alt="GitHub Stars" />
    </a>
    <a href="LICENSE">
      <img src="https://img.shields.io/badge/License-MIT-blue?style=flat-square" alt="MIT License" />
    </a>
    <img src="https://img.shields.io/badge/Platform-Android-3DDC84?style=flat-square" alt="Android" />
    <img src="https://img.shields.io/badge/Flutter-Dart-02569B?style=flat-square" alt="Flutter" />
  </p>

  <p>
    <a href="https://github.com/naimurhamim/h-todo-ai/releases/latest"><strong>Download Latest APK</strong></a>
    &nbsp;&middot;&nbsp;
    <a href="https://aitodo.naimurrashid.dev">Live Website</a>
    &nbsp;&middot;&nbsp;
    <a href="https://aitodo.naimurrashid.dev/#demo">Watch Setup Tutorial</a>
  </p>
</div>

---

## Demo

<table>
  <tr>
    <th width="50%">AI Auto-Plan in Action</th>
    <th width="50%">Full Setup &amp; API Key Tutorial (2:41)</th>
  </tr>
  <tr>
    <td align="center" valign="top">
      <img src="docs/assets/media/ai-auto-plan-demo.gif" alt="H-TODO AI natural-language task creation demo" width="260" />
      <p><sub>Describe tasks naturally in English, Bengali, or Banglish to generate schedules and checklists instantly.</sub></p>
    </td>
    <td align="center" valign="top">
      <a href="https://aitodo.naimurrashid.dev/#demo">
        <img src="docs/assets/media/tutorial-poster.jpg" alt="H-TODO AI setup and live AI tutorial video" width="230" />
      </a>
      <p>
        <a href="https://aitodo.naimurrashid.dev/#demo"><strong>Watch Video on Website</strong></a>
        &nbsp;&middot;&nbsp;
        <a href="docs/assets/media/setup-and-ai-tutorial.mp4">Direct MP4</a>
      </p>
      <p><sub>Walkthrough of getting a free API key, adding it in the app, and using live AI Auto-Plan.</sub></p>
    </td>
  </tr>
</table>

---

## Key Features

- **Inbox, Quick Add & Month Calendar** — Capture undated ideas in `Inbox`, add scheduled tasks in one line with `Quick Add`, and switch seamlessly between week strips, expandable month calendar grids, and full timelines.
- **Natural-Language AI & Manual Repeat** — Turn plain notes or class notices in English, Bengali, or Banglish into structured tasks, or set `Daily`, `Weekdays`, `Weekly`, and `Monthly` repeat schedules directly in the editor.
- **Share-to-App & Clickable Notes** — Share text directly from WhatsApp, Telegram, or browsers into `AI Auto-Plan`, open links right from task notes, and export schedules as `.ics` calendar events.
- **Bring Your Own Free API Key (BYOK)** — Works with Groq, Google Gemini, OpenRouter, xAI Grok, and custom OpenAI-compatible endpoints with automatic provider failover and a built-in setup guide in English and Bengali.
- **Offline-First & Built-In Focus Timer** — Plan, search, sort, pin priority tasks, multi-select for bulk actions, recover deleted tasks from 30-day `Recently Deleted`, and run Pomodoro focus/break sessions offline.
- **Interactive Android Home Widgets & Exact Alarms** — Check off daily tasks and track deadlines from `Today & Tasks` and `Next Up Focus` home widgets, backed by 5 alert tones and `Mark Done` / `Snooze 1h` notification actions.
- **Privacy & Optional Backup** — Lock the app with PIN or biometrics, export/import local JSON backups, or enable optional private Google Drive sync.
- **One-Tap In-App Updates & OTA Patches** — Download and launch new APK releases directly inside the app with live progress, plus instant Shorebird over-the-air patches between full releases.
- **Light & Dark Glass UI** — Clean Liquid Glass design tailored for everyday readability on Android.

---

## Installation

1. Download the latest Universal APK (`H-TODO-AI-v1.5.1-universal.apk`) from [GitHub Releases](https://github.com/naimurhamim/h-todo-ai/releases/latest) and install it on your Android device.
2. Start planning immediately offline — no login required.
3. *(Optional)* Open **Profile -> AI API Keys** and follow the in-app **API Key Guidebook** to connect a free AI key in a couple of minutes.

---

## Tech Stack

- **Framework:** Flutter (Dart)
- **Platform:** Android (Native Home Widgets, Share Sheet Intent & Exact Alarms)
- **AI Providers:** BYOK REST clients (Groq, Gemini, OpenRouter, xAI Grok)
- **Storage & Export:** Offline local storage, 30-day Trash recovery, `.ics` calendar export, portable JSON backup, optional Google Drive sync

---

## Build from Source

```bash
git clone https://github.com/naimurhamim/h-todo-ai.git
cd h-todo-ai
flutter pub get
flutter run
```

Run tests or build a release APK:

```bash
flutter analyze
flutter test
flutter build apk --release
```

> **Note:** Google Drive Sync is optional. Add your own `android/app/google-services.json` only if you want to compile with Google Sign-In enabled.

---

## License

This project is licensed under the [MIT License](LICENSE).

## Author

**MD Naimur Rashid** — [Website](https://naimurrashid.dev/) &middot; [GitHub](https://github.com/naimurhamim) &middot; [LinkedIn](https://www.linkedin.com/in/md-naimur-rashid/)
