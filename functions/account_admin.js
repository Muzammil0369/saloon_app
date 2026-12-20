const {onCall, HttpsError} = require("firebase-functions/v2/https");
const admin = require("firebase-admin");

// Admin-only: deletes a customer or shop owner completely
// (Firebase Auth login + Firestore data). Called from the admin app.
exports.adminDeleteAccount = onCall({region: "us-central1"}, async (request) => {
  const callerUid = request.auth && request.auth.uid;
  if (!callerUid) {
    throw new HttpsError("unauthenticated", "Sign in required.");
  }

  const db = admin.firestore();

  // Only users whose users/{uid}.role is 'admin' may call this.
  const callerDoc = await db.collection("users").doc(callerUid).get();
  if (!callerDoc.exists || callerDoc.data().role !== "admin") {
    throw new HttpsError("permission-denied", "Admins only.");
  }

  const {targetUid, role} = request.data || {};
  if (typeof targetUid !== "string" || !targetUid) {
    throw new HttpsError("invalid-argument", "targetUid is required.");
  }
  if (role !== "customer" && role !== "owner") {
    throw new HttpsError("invalid-argument", "role must be 'customer' or 'owner'.");
  }
  if (targetUid === callerUid) {
    throw new HttpsError("failed-precondition", "An admin cannot delete their own account.");
  }

  // 1. Remove the Firebase Auth login first, so the person cannot sign in
  //    to a half-deleted account. Ignore "already deleted".
  try {
    await admin.auth().deleteUser(targetUid);
  } catch (e) {
    if (e.code !== "auth/user-not-found") {
      throw new HttpsError("internal", "Could not delete login: " + e.message);
    }
  }

  // 2. Remove Firestore data.
  const deleteQuery = async (query) => {
    const snap = await query.get();
    const batch = db.batch();
    snap.docs.forEach((d) => batch.delete(d.ref));
    if (!snap.empty) await batch.commit();
  };

  if (role === "customer") {
    await db.collection("users").doc(targetUid).delete();
    await db.collection("wallets").doc(targetUid).delete();
    await deleteQuery(db.collection("bookings").where("customerId", "==", targetUid));
    await deleteQuery(db.collection("transactions").where("userId", "==", targetUid));
  } else {
    await db.collection("owners").doc(targetUid).delete();
    await db.collection("owner_private").doc(targetUid).delete();
    await db.collection("users").doc(targetUid).delete();
  }

  return {ok: true};
});
