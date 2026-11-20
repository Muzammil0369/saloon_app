// move_worker_cnic.js
// Copies workers[].cnic and workers[].fatherName from owners/{id} into
// owner_private/{id}.workers, then removes those two fields from the public owners doc.
// Usage: node move_worker_cnic.js --dry   (report only)
//        node move_worker_cnic.js         (move)

const admin = require('firebase-admin');
const DRY = process.argv.includes('--dry');

admin.initializeApp({ credential: admin.credential.applicationDefault() });
const db = admin.firestore();

(async () => {
  const snap = await db.collection('owners').get();
  let moved = 0;
  for (const doc of snap.docs) {
    const workers = doc.get('workers');
    if (!Array.isArray(workers)) continue;
    if (!workers.some((w) => w && (w.cnic || w.fatherName))) continue;

    const privateList = workers.map((w) => ({
      name: w.name ?? '',
      fatherName: w.fatherName ?? '',
      cnic: w.cnic ?? '',
    }));
    const publicList = workers.map((w) => {
      const { cnic, fatherName, ...rest } = w;
      return rest;
    });

    console.log(`owners/${doc.id}: moving CNIC for ${workers.length} workers`);
    if (DRY) continue;

    await db.collection('owner_private').doc(doc.id).set({ workers: privateList }, { merge: true });
    await doc.ref.update({ workers: publicList });
    moved++;
  }
  console.log(DRY ? 'Dry run complete, nothing written.' : `Done. Owners updated: ${moved}`);
})().catch((e) => {
  console.error(e);
  process.exit(1);
});