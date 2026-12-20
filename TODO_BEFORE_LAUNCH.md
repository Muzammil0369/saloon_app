# Salonify: Before Launch

Last updated: 20 Dec 2026
Code deadline: 31 Dec 2026. Play upload: 1 Jan 2026.

Status key: [x] done in code, [ ] still to do, [~] done but not yet tested on a phone.

---

## 1. Blockers

- [ ] **Google Cloud Blaze billing.** Card is declined by the Google Cloud console (error OR_BACR2_31, Meezan Visa). Cloud Functions cannot be deployed until this is fixed.
  - Workaround in use: `functions/delete_account.js` (manual admin delete from the PC).
- [ ] Deploy Cloud Functions once Blaze is active (`firebase deploy --only functions`).

---

## 2. Account deletion

- [x] Customer self-delete: bookings, addresses, wallet, user doc, then Auth login. Transactions are kept as financial records.
- [x] Owner self-delete: bookings, services, ads, wallet, owner doc, user doc, then Auth login.
- [x] Re-authentication before any delete (`reauthenticateForDeletion`).
- [x] Manual admin script `functions/delete_account.js` (dry run tested on a test account).
- [x] `functions/account_admin.js` written and syntax-checked. Not deployed (Blaze blocked).
- [ ] Add `exports.adminDeleteAccount = require("./account_admin").adminDeleteAccount;` to `functions/index.js` when deploying.
- [ ] Wire admin delete buttons in `user_management_screen.dart` to `adminDeleteAccount`.
- [ ] Shop delete from admin should also remove `owner_private` (CNIC, father's name).
- [ ] Keep the service-account key out of the repo (`F:\keys\` only).

---

## 3. Guest mode

- [x] Guests can browse the home, explore, and salon pages without signing in.
- [x] Guest stays in guest mode after the app is closed and reopened.
- [x] Booking, favourites, reviews, and urgent booking require sign-in. A popup explains this, with Log in, Register, and Not now.
- [x] Popup works in light and dark themes.
- [x] Urgent booking: guests pick services, then sign in before the slot search runs.
- [x] Login and registration: back goes to the welcome screen, not the customer tabs.
- [x] Guest notifications: no permission errors (bell and list show a sign-in prompt).
- [ ] Guest popup on the **favourites heart** (needs `favourite_button.dart` and `favourites_controller.dart`).
- [ ] Guest popup on the **home notification bell** (`customer_home_screen.dart`).
- [ ] Option A, later: public read of `slot_locks` so guests can see free slots without signing in. Needs a rules change and `booking_lock_service.dart`.
- [~] Logging out returns the user to guest browsing. Decide whether logout should go to the welcome screen instead.

---

## 4. Theme

- [x] App follows the phone's dark/light setting by default (System default).
- [x] Five themes: System default, Light, Dark, Blush, Midnight.
- [x] Theme picker sheet (`theme_picker.dart`).
- [x] Each theme has its own colours on every screen (`theme_helper.dart`).
- [x] Theme row sits in the Preferences section of both profile screens, below Language.
- [~] Test all five themes on the phone, including switching while a popup is open.
- [ ] Optional: make `AppTheme.dark` button styles match light, to avoid the text-style interpolation glitch app-wide.

---

## 5. Navigation and home

- [x] Customer bottom bar: Home, Explore, My Bookings, Profile, with a round search button.
- [x] Home screen restored to the original layout (search bar, urgent booking card, nearby ads, salon list).
- [~] Glass / blur navigation bar was tried and dropped. Revisit later as a separate change.
- [~] Search screen: results appear on Enter or the search button, not while typing.
- [~] Search screen field matches the Explore search bar in every theme.
- [ ] Owner profile: confirm the new section layout on a phone.

---

## 6. Testing (before 1 Jan)

- [ ] `flutter analyze` on the whole project. Fix errors. Warnings are acceptable if they are not in new code.
- [ ] Full restart on a real phone (not hot reload) after each batch of changes.
- [ ] Guest flow: browse, restart app, Book, Find in urgent booking.
- [ ] Customer flow: book a salon, cancel, reschedule, leave a review.
- [ ] Owner flow: edit business info, services, staff, business hours, payment QR.
- [ ] Admin: delete test accounts with the script, confirm login is gone.
- [ ] Location: guest sees nearby salons and distances.

---

## 7. Security and data

- [ ] Deploy Firestore rules after testing: `firebase deploy --only firestore:rules`.
- [ ] Known trade-offs to accept or fix:
  - `users` and `bookings` are readable by any signed-in user.
  - Owner rating is editable by signed-in users.
  - `notifications` create is open.
- [ ] Confirm no secrets are committed (service-account keys, `key.properties`, `.env`).

---

## 8. Repo cleanup

- [ ] Run `cleanup-repo.sh` (or remove stray files by hand) so only the project source is committed.
- [ ] Remove `outputs/` and patch files from the repo if they were copied in.

---

## 9. Play Console

- [ ] Closed test: at least 12 testers for 14 days. Confirm the count before 1 Jan.
- [ ] Privacy policy URL, live and linked in the listing.
- [ ] Data safety form: location, account data, bookings, payments.
- [ ] Store listing: title, short and full description, icon, feature graphic.
- [ ] Phone screenshots (at least 2).
- [ ] Content rating questionnaire.
- [ ] Upload the signed release build (`flutter build appbundle --release`).
- [ ] Target 1 Jan 2026 for the upload.

---

## Notes

- Keep `key.properties` and the Firebase admin key out of Git.
- When a file is replaced from outputs, check its folder in the project before copying.
