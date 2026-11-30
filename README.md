<div align="center">
  <img src="assets/images/app_logo.png" alt="H-TODO AI Logo" width="84" />
  <h1>H-TODO AI</h1>
  <p><strong>AI-powered glassmorphic Android task &amp; academic schedule planner in English, Bengali, and Banglish</strong></p>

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
    <img src="https://img.shields.io/badge/Built%20with-Flutter-02569B?style=flat-square" alt="Flutter" />
  </p>

  <p>
    <a href="https://aitodo.naimurrashid.dev">Interactive Showcase Website</a> &middot;
    <a href="https://github.com/naimurhamim/h-todo-ai/releases/latest">Download Latest APK</a> &middot;
    <a href="https://aitodo.naimurrashid.dev/#demo">Watch Full Video Tutorial</a>
  </p>
</div>

---

## Live Demo & Setup Walkthrough

<table>
  <tr>
    <th width="50%">AI Auto-Plan Live Demo</th>
    <th width="50%">Complete Setup &amp; API Key Tutorial (2:41)</th>
  </tr>
  <tr>
    <td align="center" valign="top">
      <img src="docs/assets/media/ai-auto-plan-demo.gif" alt="H-TODO AI natural-language task creation demo" width="260" />
      <p><sub>Type or paste any schedule in English, Bengali, or Banglish — tasks, checklists, and deadlines appear instantly.</sub></p>
    </td>
    <td align="center" valign="top">
      <a href="https://aitodo.naimurrashid.dev/#demo">
        <img src="docs/assets/media/tutorial-poster.jpg" alt="H-TODO AI Full Setup and Live AI Video Tutorial" width="230" />
      </a>
      <p>
        <a href="https://aitodo.naimurrashid.dev/#demo"><strong>Watch on Showcase Site (Streaming Player)</strong></a><br />
        <a href="docs/assets/media/setup-and-ai-tutorial.mp4">Direct MP4 Video File</a>
      </p>
      <p><sub>Step-by-step walkthrough: creating a free AI console account, copying &amp; pasting the API key in Profile, testing, and using live AI Auto-Plan.</sub></p>
    </td>
  </tr>
</table>

---

## What Makes H-TODO AI Different

- **Swipe Gestures & Incomplete Bucket:** Right-swipe any task card to complete (warm orange tint + haptic feedback + top floating `Undo / OK` bar), or left-swipe (neutral gray tint) to hold it in `Incomplete`. Missed past tasks gather automatically in `Incomplete` with a one-tap `Move to Today` button.
- **Fast Search & Dynamic Overview:** Instant live search bar in `Plan Your Day` filtering across titles, courses, notes, and subtasks; dynamic `Overview` filter chips displaying only active categories plus `Incomplete`, alongside a 7-day focus and streak badge.
- **Native Controllable Android Home Widgets:** Two resizable Light/Dark glassmorphic widgets (`Today & Tasks` with direct task checkboxes, progress bar, `+`, and `AI`; `Next Up Focus` with live upcoming countdown and 1-tap `Done`).
- **Custom Notification Sounds & Quick Actions:** Five reminder tones (`Default`, `Chime`, `Bell`, `Pulse`, `Silent`) with built-in `Preview` and `System Sound` controls in Profile -> Reminders, plus `Mark Done` and `Snooze 1h` buttons directly on Android notifications.
- **Multilingual AI Auto-Plan + Bilingual API Key Guidebook:** Paste class notices, exam schedules, or syllabi in English, Bengali (`বাংলা`), or Banglish for structured task and checklist extraction. Includes a built-in step-by-step **API Key Guidebook** (English default + Bengali toggle) for Groq, Gemini, OpenRouter, and Grok.
- **Offline Quick Presets & 400-Task Recurring Engine:** One-tap 0-token offline Q&A (`Today`, `Tomorrow`, `This Week`, `Next Due`, `Overdue`, `Summary`) and recurring templates expanding up to **400 tasks / 366 days** locally in ~1–2 seconds with `bulk_delete`, `bulk_reschedule`, `bulk_update`, and `bulk_complete` + top floating `Undo / OK`.
- **Multi-Provider BYOK AI & Atomic Auto-Failover:** Use free API keys (including comma-separated backup keys) for **Groq**, Google Gemini, OpenRouter, xAI Grok, or any custom OpenAI-compatible API with automatic failover across models and providers.
- **Strict Exact Alarms & 99-Alarm Rolling Window:** Default reminders at `4:00 PM` day-before and `10:00 PM` due-day (or exact custom time without double-firing), cleanly synced across a 99-alarm rolling queue.
- **21 Built-in Categories & Custom Types:** Automatic EN/BN category detection plus `+ Custom` task types with a 30-icon picker synced across tasks and backups.
- **Privacy, App Lock, Private Google Drive Sync & Lean R8 Build:** Optional 4-digit PIN & biometric lock, silent background Google Drive (`appDataFolder`) sync + portable JSON export/import, GitHub update alerts, and Android R8 code & resource shrinking (`57.35 MB` release APK).

## Interactive Showcase Website (`docs/`)

Hosted via GitHub Pages at **https://aitodo.naimurrashid.dev** (`docs/CNAME`):
- Embedded AI demo GIF and streaming MP4 setup tutorial player (`#demo`).
- Interactive desktop and mobile glassmorphism phone simulator covering all 4 screens (`Overview`, `Plan Your Day`, `AI Auto-Plan`, `Profile & Security`) with curved SVG callouts and mobile hotspot pins.
- Bilingual `EN / বাংলা` switch, synced Light/Dark Glass toggle, live GitHub Releases APK download link, and direct `Star on GitHub` CTA.

## Local Setup

1. Place your Google Sign-In Android OAuth config at `android/app/google-services.json` (gitignored; required only if building Google Drive Sync).
2. Install dependencies:
   ```bash
   flutter pub get
   ```
3. Run static analysis and tests:
   ```bash
   flutter analyze
   flutter test
   ```
4. Build or run on Android:
   ```bash
   flutter run
   flutter build apk --release
   ```

## License

Released under the [MIT License](LICENSE).

## Developer

- **Name:** MD Naimur Rashid
- **Website:** https://naimurrashid.dev/
- **GitHub:** https://github.com/naimurhamim
- **LinkedIn:** https://www.linkedin.com/in/md-naimur-rashid/
