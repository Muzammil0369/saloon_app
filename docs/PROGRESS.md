# Salonify: launch progress

Last updated: 2026-12-31 (after commit b3cbc0d)

Read this file first at the start of every session. Update it in the same commit as each change.

Status key: DONE = built and confirmed working. DEPLOYED = shipped, not fully tested. CODED = written, not yet deployed or tested. OPEN = not started.

## Where we start next

1. Deploy the latest code (see "Deploy checklist" below).
2. Test the owner document re-upload flow end to end (P0-1).
3. Work through the P0 list in order.

## Deploy checklist

Run from the project folder (`F:\flutter projects\saloon_app`):

```
flutter build web
flutter build web -t lib/admin_main.dart -o build/web_admin
firebase deploy --only hosting
```

Supabase functions are deployed by pasting the file into the dashboard editor. Verify JWT must be OFF for `upload-media`, `document-fix` and `send-owner-message`.

## P0: before launch

| # | Item | Status | Notes |
|---|------|--------|-------|
| 1 | Document re-upload flow, end to end | DEPLOYED | Owner page, `document-fix` function, admin request dialog, email + in-app notification + push. Test: email in inbox or spam, push on owner's phone, owner uploads, admin sees "re-uploaded" banner, photos load, approve. |
| 2 | Profile and logo photos on all screens | CODED | Upload service moved to XFile (works on web). Callers updated. Admin list shows photos. Test one customer and one shop after deploy. |
| 3 | Urgent booking staff pool | UNKNOWN | Fix was written earlier. Confirm it's applied in `urgent_booking_screen.dart`. A removed worker must not be bookable. |
| 4 | Payment sheet not closing | OPEN | Server marks booking paid, but the sheet sometimes stays open. Test latest version. If it still fails, send `payment_controller.dart` and console output. |
| 5 | Staff removal Firestore index | UNKNOWN | Confirm the `bookings` index shows "Enabled". Then test remove. |
| 6 | Staff add, edit, remove end to end | CODED | Include the blocked-removal case (worker with upcoming bookings) and the skeleton while saving. |
| 7 | Hardcoded QR signing secret | OPEN | `lib/core/services/security_service.dart` line 12. The repo was public, so treat it as leaked. Move signing to a server function, or rotate the key. |
| 8 | Restrict Android Google API key | OPEN | Limit to package `com.mzappstudio.salonify` and the release and debug SHA-1. |
| 9 | Git history secret check | OPEN | Only a shallow clone was checked. Scan full history for old secrets. Rotate any found. |
| 10 | Revoke old Gmail App Password | OPEN | It appeared in a screenshot. Create a new one and update the `GMAIL_APP_PASSWORD` Supabase secret. |
| 11 | Delete orphan auth account | OPEN | `cosmos0369interstellar@gmail.com`. |
| 12 | Play Store: app icon | OPEN | Launcher icons are still Flutter defaults. Use `flutter_launcher_icons`. |
| 13 | Play Store: privacy policy | OPEN | Needs a hosted URL. Linked in the Play Console listing. |
| 14 | Play Store: Data Safety form | OPEN | Must match what the app collects: location, photos, phone number, CNIC. |
| 15 | Play Store: release signing | OPEN | Keystore at `C:\keys\upload-keystore.jks`. Add the Play App Signing SHA-1 to Firebase. Back up the keystore. |
| 16 | Play Store: closed test | OPEN | 12 testers for 14 days. Start as early as possible, because it runs in the background. |

## P1: before or just after release

| # | Item | Status | Notes |
|---|------|--------|-------|
| 17 | Notification screens | UNKNOWN | Customer and owner screens were fake data earlier. Test they show real notifications. |
| 18 | Explore tab icon | OPEN | Change the search icon to a compass or grid icon in `customer_main_wrapper.dart`. |
| 19 | Skeleton loading on explore, salon detail, staff member screens | OPEN | Needs those screen files to wire in. |
| 20 | `confirm-salon-payment` trusts the amount sent by the app | OPEN | Server should compute the amount from the booking. |
| 21 | Slot picker does not grey out overlapping slots | OPEN | |
| 22 | `registerSalon` sets `isActive` and `showOnMap` true before approval | OPEN | Check whether customer screens hide unapproved salons. |
| 23 | Shop delete order | OPEN | `_deleteShop` deletes the profile first. Delete dependents first, profile last. Also delete `owner_private` and photos. |
| 24 | Customer delete order | OPEN | Same fix: bookings before profile. |
| 25 | Admin delete buttons not wired | OPEN | Connect to `adminDeleteAccount`. |
| 26 | Guest sign-in prompts missing | OPEN | Favourite heart and notification bell. |
| 27 | Public repo leftovers | OPEN | Remove `TODO_BEFORE_LAUNCH.md`, `GEMINI.md`, `DATABASE_SCHEMA.md` if still in the repo. |
| 28 | `dart:io` imports break on web | OPEN | About 13 files. Only matters if you ship web features beyond the ones fixed. |
| 29 | Analyzer warnings | OPEN | Run `flutter analyze`. Last count was 46, including four `use_build_context_synchronously`. |
| 30 | Privacy policy, hosted | OPEN | Same as item 13. |

## P2: after launch, with real users

- Booking order: staff selection before date and time.
- "Any available" staff option for normal booking.
- Confirm summary card above the confirm button.
- Owner ads system. Check whether it exists before planning work.
- Commission system (0% at launch). Payment gateway (EasyPaisa or JazzCash).
- Phone OTP (email verification is used for launch).
- Cloud Functions: blocked by Blaze billing. Supabase Edge Functions are used instead.

## Architecture notes

- Firebase: Auth, Firestore, Hosting. Sites: `saloon-app-d8686` (customer and owner app, `build/web`) and `salonify-admin` (admin, `build/web_admin`).
- Supabase project `rzypfwjhngpwlxfbxtcg`: Edge Functions `upload-media`, `send-owner-message`, `document-fix`, plus older ones (wallet, notifications, QR).
- Storage: `public-media` (public kinds: avatar, salon, gallery, ad, qr, worker) and `private-docs` (private kinds: cnic_front, cnic_back, shop_license, owner_photo). Private files are read through 5-minute signed links, admin only.
- Firestore collections: `users`, `owners`, `owner_private` (CNIC, licence, worker CNIC), `bookings`, `services`, `notifications`, `audit_logs`, `moderation_logs`, `wallets`, `ads`.
- Owner registration status flow: `pending` → `approved` (set by admin). `docFix.status` on the owner doc: `requested` → `resubmitted`.

## Session log

- 2026-12-31: Document re-upload flow built and deployed. Admin shop details screen. Photo upload fix for web (XFile). Admin list shows photos. Repo pushed (b3cbc0d) and made private (20 Nov).
- 2026-11-20: Staff add, edit, remove. Skeletons. Payment fixed server-side. Images moved to Supabase.
