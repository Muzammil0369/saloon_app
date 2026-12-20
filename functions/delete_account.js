// Usage (run from the project root, outside the repo for the key file):
//   node functions\delete_account.js <uid> <customer|owner> <path-to-service-account.json> [--dry-run]
//
// Deletes a customer or shop owner: Firebase Auth login + Firestore data.
// Same behaviour as functions/account_admin.js, run manually from your PC.
// Never commit the service account key.

const admin = require("firebase-admin");

const [uid, role, keyPath, flag] = process.argv.slice(2);
const dryRun = flag === "--dry-run";

if (!uid || !["customer", "owner"].includes(role) || !keyPath) {
  console.error("Usage: node delete_account.js <uid> <customer|owner> <key.json> [--dry-run]");
  process.exit(1);
}

admin.initializeApp({credential: admin.credential.cert(require(require("path").resolve(keyPath)))});

const db = admin.firestore();

async function countQuery(query) {
  const snap = await query.get();
  return snap;
}

async function deleteQuery(label, query) {
  const snap = await query.get();
  console.log(`${label}: ${snap.size} document(s)`);
  if (dryRun || snap.empty) return;
  const batch = db.batch();
  snap.docs.forEach((d) => batch.delete(d.ref));
  await batch.commit();
}

async function deleteDoc(label, ref) {
  const snap = await ref.get();
  console.log(`${label}: ${snap.exists ? "exists" : "missing"}`);
  if (!dryRun && snap.exists) await ref.delete();
}

(async () => {
  console.log(dryRun ? "DRY RUN, nothing will be deleted" : "DELETING");

  // Auth login
  try {
    const user = await admin.auth().getUser(uid);
    console.log(`Auth login: found (${user.email || user.phoneNumber || "no email"})`);
    if (!dryRun) await admin.auth().deleteUser(uid);
  } catch (e) {
    if (e.code === "auth/user-not-found") {
      console.log("Auth login: already deleted");
    } else {
      throw e;
    }
  }

  if (role === "customer") {
    await deleteDoc("users", db.collection("users").doc(uid));
    await deleteDoc("wallets", db.collection("wallets").doc(uid));
    await deleteQuery("bookings", db.collection("bookings").where("customerId", "==", uid));
    await deleteQuery("transactions", db.collection("transactions").where("userId", "==", uid));
  } else {
    await deleteDoc("owners", db.collection("owners").doc(uid));
    await deleteDoc("owner_private", db.collection("owner_private").doc(uid));
    await deleteDoc("users", db.collection("users").doc(uid));
  }

  console.log("Done.");
  process.exit(0);
})().catch((e) => {
  console.error("FAILED:", e);
  process.exit(1);
});
