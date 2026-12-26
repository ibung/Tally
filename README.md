<div align="center">

<img src="assets/icons/tallyAppIcon.png" width="96" alt="Tally icon" />

# Tally

**A personal finance app that tells you what your month will look like before it happens.**

Track spending across wallets, plan fixed costs with **Kuota**, and see how much money you will have left at the end of the month.

[![Download APK](https://img.shields.io/badge/Download-APK-black?style=for-the-badge&logo=android)](https://github.com/ibung/Tally/releases/latest/download/Tally.apk)
&nbsp;
![Flutter](https://img.shields.io/badge/Flutter-3.41-02569B?style=for-the-badge&logo=flutter)
![Platform](https://img.shields.io/badge/Android-7.0%2B-3DDC84?style=for-the-badge&logo=android&logoColor=white)

</div>

---

## Screenshots

| Home | History | Wallets | Kuota |
|:---:|:---:|:---:|:---:|
| <img src="docs/screenshots/01_beranda.png" width="200" /> | <img src="docs/screenshots/02_riwayat.png" width="200" /> | <img src="docs/screenshots/03_dompet.png" width="200" /> | <img src="docs/screenshots/04_kuota.png" width="200" /> |

| Categories | Category details | Record a transaction | Report |
|:---:|:---:|:---:|:---:|
| <img src="docs/screenshots/05_kategori.png" width="200" /> | <img src="docs/screenshots/07_kategori_detail.png" width="200" /> | <img src="docs/screenshots/06_catat.png" width="200" /> | <img src="docs/screenshots/08_laporan.png" width="200" /> |

> The app UI is in Bahasa Indonesia and amounts are in Rupiah (IDR).

---

## Why Tally?

Most expense trackers tell you where your money **went**. Tally was built to answer a different question: *"I just got paid. After my fixed costs, how much do I actually have to live on this month?"*

That is what **Kuota** (quota) is for.

### Kuota: plan the month, not just the day

A Kuota is a spending limit you set for something you pay regularly: rent, internet, food, transport.

- **Daily kuota**: e.g. *Food, Rp 25.000/day*. Tally counts it for every day of the calendar month: Rp 25.000 × 31 days = **Rp 775.000** for December.
- **Monthly kuota**: e.g. *Rent, Rp 1.200.000/month*. Counted once per month.

Tally adds them up into your **monthly plan**, tracks what you have spent against each kuota, and shows:

- **Planned vs. spent** for the month, with the remaining amount ("Tabungan/Sisa").
- **Overspending cover**: if one kuota goes over, the excess is taken from the remaining amount of the others.
- **End-of-month estimate**: your total balance, plus anything already recorded for later this month, minus the part of the plan you have not spent yet. That is roughly what you will have left on the last day of the month if you stick to your plan.

> Example: you have Rp 3.000.000 on the 1st, rent is Rp 1.200.000 and food is Rp 25.000/day (Rp 775.000 in December). Tally shows an end-of-month estimate of **Rp 1.025.000**, and keeps it up to date as you spend.

---

## Features

**Home**
- Total balance across all active wallets and the end-of-month estimate, always as of today.
- Daily income, expenses and net cash flow, with a date navigator to look back at any day.
- This month's kuota progress and the day's transactions.

**Transactions**
- Record income, expenses and transfers between wallets.
- Link an expense to a kuota and a category, add a note, pick the date and time.

**History**
- Full transaction history grouped by day.
- Search by note, category or wallet; filter by type, wallet, category and date range.
- Totals of money in and out for whatever you filtered.

**Wallets**
- Multiple wallets (cash, bank, e-wallet, other) with live balances.
- **Balance correction**: edit a wallet's balance to match reality. The difference is recorded today as a *Koreksi Saldo* entry and is excluded from income/expense reports.

**Kuota**
- Daily and monthly quotas, filterable and pausable.
- Monthly plan, spent, remaining, and end-of-month estimate.

**Categories**
- Spending or income breakdown as a donut or ranked bar chart.
- Periods: this month, last month, last 30 days, all time.
- Every category keeps its own color, on every screen and in the report.
- Tap a category to see its latest transactions (date, note, amount); open the full list in History with one tap.

**Reports**
- Summary, trend and category breakdown for this month, last month, the last 3 months, this year or a custom range, compared with the period before it.
- The same report as a PDF: preview, share or print directly from the app.

**Reminder**
- Optional daily notification to record your spending, at one to three times you choose (off by default).
- Skips the day if you have already recorded something. Tapping it opens the record form.

**Backup & sync**
- Optional sign-in with Google to back up and sync your data to your own Google Drive (app-private folder).
- Works fully offline. Without signing in, data stays on your phone.

**Other**
- Light and dark theme, with a color for each section.
- Layouts adapt to small screens and large text sizes.

---

## Install (Android)

1. Download **[Tally.apk](https://github.com/ibung/Tally/releases/latest/download/Tally.apk)** from the [latest release](https://github.com/ibung/Tally/releases/latest).
   - `Tally.apk` works on every Android phone.
   - `Tally-arm64-v8a.apk` is a smaller build for most phones from the last few years (64-bit ARM).
2. Open the file on your phone. If Android asks, allow your browser or file manager to **install unknown apps**.
3. Tap **Install** and open Tally.

Requirements: Android 7.0 (API 24) or newer.

> **Google Drive sync is invite-only for now.** The Google sign-in for this app is still in testing mode, so only accounts registered by the developer can use backup & sync. Everything else works without signing in. If you want sync, [contact the developer](https://github.com/ibung) or [open an issue](https://github.com/ibung/Tally/issues) with the Google account you want to use, and you will be added as a tester.

---

## Tech stack

| Area | Library |
|---|---|
| Framework | [Flutter](https://flutter.dev) (Dart 3) |
| State management | [flutter_riverpod](https://pub.dev/packages/flutter_riverpod) |
| Navigation | [go_router](https://pub.dev/packages/go_router) (`StatefulShellRoute` bottom tabs) |
| Local database | [sqflite](https://pub.dev/packages/sqflite) (SQLite, indexed queries) |
| Preferences | [shared_preferences](https://pub.dev/packages/shared_preferences) |
| Reminders | [flutter_local_notifications](https://pub.dev/packages/flutter_local_notifications) (exact alarms, with a fallback to inexact ones when the permission is off) |
| Google sign-in & Drive | [google_sign_in](https://pub.dev/packages/google_sign_in), [googleapis](https://pub.dev/packages/googleapis) (Drive `appDataFolder`) |
| PDF reports | [pdf](https://pub.dev/packages/pdf), [printing](https://pub.dev/packages/printing) |
| Formatting | [intl](https://pub.dev/packages/intl) (`id_ID` dates and Rupiah) |
| Testing | [flutter_test](https://api.flutter.dev/flutter/flutter_test/flutter_test-library.html), [sqflite_common_ffi](https://pub.dev/packages/sqflite_common_ffi) for tests on a real SQLite database |

---

## Project structure

```
lib/
├── core/
│   ├── database/      # SQLite schema, migrations, Drive merge
│   ├── router/        # go_router configuration
│   ├── services/      # Google auth, Drive sync, PDF report generation
│   ├── theme/         # Light & dark theme, section and category colors
│   └── utils/         # Currency and date formatters
├── features/          # One folder per screen, each with presentation/providers/widgets
│   ├── dashboard/     # Home
│   ├── history/
│   ├── wallets/
│   ├── budgets/       # Kuota
│   ├── categories/
│   ├── transactions/  # Transaction form & shared transaction providers
│   ├── reminders/     # Daily reminder notification
│   ├── reports/
│   ├── sync/
│   └── splash/
└── shared/
    ├── models/        # Wallet, transaction, kuota, category, report models
    ├── repositories/  # SQL access per table
    └── widgets/       # App scaffold, shared dialogs
test/
├── blackbox/          # End-to-end widget tests of the whole app on a real database
└── *_test.dart        # Unit and widget tests per feature
```

---

## Build from source

Requirements: Flutter 3.41 or newer (Dart 3.4+), Android SDK, and a device or emulator.

```bash
git clone https://github.com/ibung/Tally.git
cd Tally
flutter pub get

# Run in debug mode on a connected device
flutter run

# Build release APKs
flutter build apk --release                  # universal APK
flutter build apk --release --split-per-abi  # smaller per-architecture APKs
```

Release builds are copied to `release/` by the Android build script.

Debug builds install as a separate app, **Tally Dev** (`com.example.tally.dev`), so they never overwrite an installed release or its data. To do the same with a release build, set a suffix: `flutter build apk --release -P tallyIdSuffix=.rel` (not copied to `release/`). Google sign-in only works for package names registered in your OAuth client, so it fails in suffixed builds unless you register them too.

> Google Drive sync in your own build needs your own OAuth client: create an Android OAuth client in Google Cloud Console with your package name and signing key's SHA-1, and enable the Google Drive API. The rest of the app works without it.

---

## Tests

```bash
flutter analyze
flutter test
```

The suite covers:

- **Blackbox tests** (`test/blackbox/`): launch the full app on a fresh SQLite database and use it like a user: navigate all tabs, record a transaction and check it in History and the wallet balance, add a wallet, form validation, theme toggle, reports.
- **Money rules** (`ledger_test.dart`): balances, corrections, transfers, archived wallets, kuota and the end-of-month estimate, against real SQLite (via `sqflite_common_ffi`).
- **Upgrade test**: a version 1 database opens with the same balances and kuota.
- **Sync tests**: several devices against a fake Google Drive, including deletions, conflicts and lost connections.
- **Layout tests**: screens and forms at 360×640 with enlarged text.
- **Unit and widget tests** for wallets, transactions, history, kuota, categories, reports and the home screen.

---

## Author

Designed and built by **[@ibung](https://github.com/ibung)**.

Found a bug or have an idea? [Open an issue](https://github.com/ibung/Tally/issues).
