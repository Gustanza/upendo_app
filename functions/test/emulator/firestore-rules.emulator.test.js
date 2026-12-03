// firestore.rules tests (@firebase/rules-unit-testing + Firestore emulator).
// Run with:  npm run test:emulator   — skipped without FIRESTORE_EMULATOR_HOST.
const { test, describe, before, after, beforeEach } = require('node:test');
const fs = require('fs');
const path = require('path');
const {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} = require('@firebase/rules-unit-testing');
const {
  doc, getDoc, setDoc, updateDoc, deleteDoc, addDoc, collection, writeBatch,
  serverTimestamp, Timestamp,
} = require('firebase/firestore');

const hasEmulator = !!process.env.FIRESTORE_EMULATOR_HOST;
let env;

const as = (uid, email) =>
  env.authenticatedContext(uid, email ? { email, email_verified: true } : {}).firestore();

async function seed(fn) {
  await env.withSecurityRulesDisabled(async (ctx) => fn(ctx.firestore()));
}

describe('firestore.rules', { skip: !hasEmulator && 'FIRESTORE_EMULATOR_HOST not set' }, () => {
  before(async () => {
    const [host, port] = process.env.FIRESTORE_EMULATOR_HOST.split(':');
    env = await initializeTestEnvironment({
      projectId: 'demo-moyo-test',
      firestore: {
        host,
        port: Number(port),
        rules: fs.readFileSync(path.join(__dirname, '../../../firestore.rules'), 'utf8'),
      },
    });
  });
  after(async () => { await env?.cleanup(); });
  beforeEach(async () => { await env.clearFirestore(); });

  describe('delete chat for me', () => {
    beforeEach(() => seed((db) => setDoc(doc(db, 'conversations/alice_bob'), {
      participants: ['alice', 'bob'],
      participantNames: { alice: 'Alice', bob: 'Bob' },
      lastMessage: { text: 'hi', senderId: 'bob' },
      updatedAt: Timestamp.now(),
      deletedAt: { bob: Timestamp.fromDate(new Date('2026-01-01')) },
    })));

    test('a participant may stamp only their own deletedAt with the server time', async () => {
      await assertSucceeds(updateDoc(doc(as('alice'), 'conversations/alice_bob'), { 'deletedAt.alice': serverTimestamp() }));
    });

    test("cannot touch the other participant's marker, other fields, or use a client time", async () => {
      const db = as('alice');
      await assertFails(updateDoc(doc(db, 'conversations/alice_bob'), { 'deletedAt.bob': serverTimestamp() }));
      await assertFails(updateDoc(doc(db, 'conversations/alice_bob'), {
        'deletedAt.alice': serverTimestamp(), lastMessage: null,
      }));
      await assertFails(updateDoc(doc(db, 'conversations/alice_bob'), { 'deletedAt.alice': Timestamp.fromDate(new Date('2030-01-01')) }));
      await assertFails(updateDoc(doc(db, 'conversations/alice_bob'), { updatedAt: serverTimestamp() }));
      await assertFails(deleteDoc(doc(db, 'conversations/alice_bob')));
    });

    test('non-participants cannot', async () => {
      await assertFails(updateDoc(doc(as('mallory'), 'conversations/alice_bob'), { 'deletedAt.mallory': serverTimestamp() }));
    });
  });

  describe('deleting 1:1 messages', () => {
    beforeEach(() => seed(async (db) => {
      await setDoc(doc(db, 'conversations/alice_bob'), { participants: ['alice', 'bob'] });
      await setDoc(doc(db, 'conversations/alice_bob/messages/m1'), { senderId: 'alice', text: 'hi', createdAt: Timestamp.now() });
    }));

    test('the sender may delete their own message', async () => {
      await assertSucceeds(deleteDoc(doc(as('alice'), 'conversations/alice_bob/messages/m1')));
    });

    test("the other participant and outsiders may not; nobody may edit", async () => {
      await assertFails(deleteDoc(doc(as('bob'), 'conversations/alice_bob/messages/m1')));
      await assertFails(deleteDoc(doc(as('mallory'), 'conversations/alice_bob/messages/m1')));
      await assertFails(updateDoc(doc(as('alice'), 'conversations/alice_bob/messages/m1'), { text: 'edited' }));
    });
  });

  // Feature E: inbox read markers / archive (per-user markers on the
  // conversation doc), blocking (users/{uid}/blocked) and allowNewChats.
  describe('inbox: read markers, archive, blocking, allowNewChats', () => {
    const { deleteField } = require('firebase/firestore');
    const past = () => Timestamp.fromDate(new Date('2026-01-01'));
    const conversation = (a, b) => ({
      participants: [a, b].sort(),
      participantNames: { [a]: a, [b]: b },
      lastMessage: null,
      updatedAt: serverTimestamp(),
    });
    const message = (uid) => ({ senderId: uid, text: 'hi', createdAt: serverTimestamp() });

    beforeEach(() => seed(async (db) => {
      await setDoc(doc(db, 'users/alice'), { fullName: 'Alice' });
      await setDoc(doc(db, 'users/bob'), { fullName: 'Bob' });
      await setDoc(doc(db, 'conversations/alice_bob'), {
        participants: ['alice', 'bob'],
        participantNames: { alice: 'Alice', bob: 'Bob' },
        lastMessage: { text: 'hi', senderId: 'bob', createdAt: past() },
        updatedAt: past(),
        lastReadAt: { bob: past() },
        archivedAt: { bob: past() },
      });
    }));

    test('a participant may set their own lastReadAt / archivedAt to the server time, and unarchive', async () => {
      const db = as('alice');
      const ref = doc(db, 'conversations/alice_bob');
      await assertSucceeds(updateDoc(ref, { 'lastReadAt.alice': serverTimestamp() }));
      await assertSucceeds(updateDoc(ref, { 'lastReadAt.alice': serverTimestamp() })); // again, later
      await assertSucceeds(updateDoc(ref, { 'archivedAt.alice': serverTimestamp() }));
      await assertSucceeds(updateDoc(ref, { 'archivedAt.alice': deleteField() }));
      // Several own markers at once (and delete-for-me still works).
      await assertSucceeds(updateDoc(ref, {
        'lastReadAt.alice': serverTimestamp(),
        'archivedAt.alice': serverTimestamp(),
        'deletedAt.alice': serverTimestamp(),
      }));
      // Bob's own markers are his to change.
      await assertSucceeds(updateDoc(doc(as('bob'), 'conversations/alice_bob'), { 'archivedAt.bob': deleteField() }));
    });

    test("cannot set the other participant's markers, a client time, remove a read marker, or other fields", async () => {
      const db = as('alice');
      const ref = doc(db, 'conversations/alice_bob');
      await assertFails(updateDoc(ref, { 'lastReadAt.bob': serverTimestamp() }));
      await assertFails(updateDoc(ref, { 'archivedAt.bob': serverTimestamp() }));
      await assertFails(updateDoc(ref, { 'archivedAt.bob': deleteField() }));
      await assertFails(updateDoc(ref, { 'lastReadAt.alice': Timestamp.fromDate(new Date('2030-01-01')) }));
      await assertFails(updateDoc(ref, { 'archivedAt.alice': past() }));
      await assertFails(updateDoc(ref, { lastReadAt: 'everything' }));
      await assertFails(updateDoc(ref, { lastReadAt: { alice: serverTimestamp() } })); // drops bob's entry
      await assertFails(updateDoc(ref, { 'lastReadAt.alice': serverTimestamp(), lastMessage: null }));
      await assertFails(updateDoc(ref, { 'lastReadAt.alice': serverTimestamp(), 'participantNames.alice': 'X' }));
      await assertFails(updateDoc(ref, { 'archivedAt.alice': serverTimestamp(), updatedAt: serverTimestamp() }));
      // A read marker can't be removed (only moved forward to "now").
      await assertSucceeds(updateDoc(ref, { 'lastReadAt.alice': serverTimestamp() }));
      await assertFails(updateDoc(ref, { 'lastReadAt.alice': deleteField() }));
      // Outsiders can't write anything.
      await assertFails(updateDoc(doc(as('mallory'), 'conversations/alice_bob'), { 'lastReadAt.mallory': serverTimestamp() }));
    });

    test('users/{uid}/blocked is owner-only (not even admins or the blocked person) and validated', async () => {
      await seed((db) => setDoc(doc(db, 'admins/boss@example.com'), {}));
      const alice = as('alice');
      const ref = doc(alice, 'users/alice/blocked/bob');
      await assertSucceeds(setDoc(ref, { name: 'Bob', blockedAt: serverTimestamp() }));
      await assertSucceeds(getDoc(ref));
      await assertFails(getDoc(doc(as('bob'), 'users/alice/blocked/bob')));
      const admin = as('boss', 'boss@example.com');
      await assertFails(getDoc(doc(admin, 'users/alice/blocked/bob')));
      await assertFails(setDoc(doc(admin, 'users/alice/blocked/carol'), { name: 'C', blockedAt: serverTimestamp() }));
      await assertFails(setDoc(doc(as('bob'), 'users/alice/blocked/carol'), { name: 'C', blockedAt: serverTimestamp() }));
      // Shape: server time, known fields only, not yourself, bounded name.
      await assertFails(setDoc(doc(alice, 'users/alice/blocked/carol'), { name: 'C', blockedAt: past() }));
      await assertFails(setDoc(doc(alice, 'users/alice/blocked/carol'), { name: 'C', blockedAt: serverTimestamp(), extra: 1 }));
      await assertFails(setDoc(doc(alice, 'users/alice/blocked/alice'), { name: 'Me', blockedAt: serverTimestamp() }));
      await assertFails(setDoc(doc(alice, 'users/alice/blocked/carol'), { name: 'x'.repeat(201), blockedAt: serverTimestamp() }));
      await assertSucceeds(deleteDoc(ref));
      // Other user subcollections keep the generic owner/admin rule.
      await assertSucceeds(setDoc(doc(alice, 'users/alice/savedPosts/p1'), { at: 1 }));
      await assertSucceeds(getDoc(doc(admin, 'users/alice/savedPosts/p1')));
      await assertFails(getDoc(doc(as('bob'), 'users/alice/savedPosts/p1')));
    });

    test('a blocked user cannot start a conversation with the blocker or message them', async () => {
      await seed(async (db) => {
        await setDoc(doc(db, 'users/bob/blocked/alice'), { name: 'Alice', blockedAt: past() });
        await setDoc(doc(db, 'users/bob/blocked/dave'), { name: 'Dave', blockedAt: past() });
      });
      // New conversation: refused for the blocked creator, fine for others.
      await assertFails(setDoc(doc(as('dave'), 'conversations/bob_dave'), conversation('dave', 'bob')));
      await assertSucceeds(setDoc(doc(as('carol'), 'conversations/bob_carol'), conversation('carol', 'bob')));
      // Existing conversation: the blocked user can't send; history stays readable.
      await assertFails(addDoc(collection(as('alice'), 'conversations/alice_bob/messages'), message('alice')));
      await assertSucceeds(getDoc(doc(as('alice'), 'conversations/alice_bob')));
      await assertSucceeds(updateDoc(doc(as('alice'), 'conversations/alice_bob'), { 'lastReadAt.alice': serverTimestamp() }));
      // The blocker isn't restricted by the rules (the app hides the composer).
      await assertSucceeds(addDoc(collection(as('bob'), 'conversations/alice_bob/messages'), message('bob')));
      // Unblocking restores sending.
      await assertSucceeds(deleteDoc(doc(as('bob'), 'users/bob/blocked/alice')));
      await assertSucceeds(addDoc(collection(as('alice'), 'conversations/alice_bob/messages'), message('alice')));
    });

    test('allowNewChats=false blocks new conversations with that user, not existing ones', async () => {
      await seed((db) => setDoc(doc(db, 'users/bob'), { fullName: 'Bob', allowNewChats: false }));
      await assertFails(setDoc(doc(as('carol'), 'conversations/bob_carol'), conversation('carol', 'bob')));
      // Bob can still start chats himself (the other side accepts by default).
      await assertSucceeds(setDoc(doc(as('bob'), 'conversations/bob_erin'), conversation('bob', 'erin')));
      // The existing chat keeps working both ways.
      await assertSucceeds(addDoc(collection(as('alice'), 'conversations/alice_bob/messages'), message('alice')));
      await assertSucceeds(addDoc(collection(as('bob'), 'conversations/alice_bob/messages'), message('bob')));
      // Explicit true, and users without a profile doc, accept new chats.
      await seed((db) => setDoc(doc(db, 'users/carol'), { fullName: 'Carol', allowNewChats: true }));
      await assertSucceeds(setDoc(doc(as('alice'), 'conversations/alice_carol'), conversation('alice', 'carol')));
      await assertSucceeds(setDoc(doc(as('alice'), 'conversations/alice_ghost'), conversation('alice', 'ghost')));
    });

    // The create rule used to check only participants/id/allowNewChats/
    // blocking, so the creator could seed the OTHER participant's markers
    // (hide the chat in their Archived, mark it read until 2099, or corrupt
    // the map so none of their marker updates pass) or fake lastMessage.
    test('conversation create: only the fields getOrCreateConversation writes', async () => {
      const carol = as('carol');
      const ref = doc(carol, 'conversations/bob_carol');
      const base = conversation('carol', 'bob');
      const future = Timestamp.fromDate(new Date('2099-01-01'));
      await assertFails(setDoc(ref, { ...base, lastReadAt: { bob: future } }));
      await assertFails(setDoc(ref, { ...base, archivedAt: { bob: serverTimestamp() } }));
      await assertFails(setDoc(ref, { ...base, deletedAt: { bob: future } }));
      await assertFails(setDoc(ref, { ...base, lastReadAt: 'x' }));
      await assertFails(setDoc(ref, { ...base, lastMessage: { text: 'hi', senderId: 'bob', createdAt: future } }));
      await assertFails(setDoc(ref, { ...base, updatedAt: future }));
      await assertFails(setDoc(ref, { ...base, participantNames: { carol: 'C', bob: 'B', mallory: 'M' } }));
      await assertFails(setDoc(ref, { ...base, extra: true }));
      await assertSucceeds(setDoc(ref, base));
      // The victim's own markers then work normally.
      await assertSucceeds(updateDoc(doc(as('bob'), 'conversations/bob_carol'), { 'lastReadAt.bob': serverTimestamp() }));
    });

    // Unread = lastMessage.createdAt (copied from the message) > lastReadAt.
    test('1:1 messages must carry the server time as createdAt', async () => {
      const db = as('alice');
      const future = Timestamp.fromDate(new Date('2099-01-01'));
      await assertFails(addDoc(collection(db, 'conversations/alice_bob/messages'), { ...message('alice'), createdAt: future }));
      await assertFails(addDoc(collection(db, 'conversations/alice_bob/messages'), { senderId: 'alice', text: 'hi' }));
      await assertSucceeds(addDoc(collection(db, 'conversations/alice_bob/messages'), message('alice')));
    });

    test("a blocked user can't answer the blocker's polls", async () => {
      await seed(async (db) => {
        await setDoc(doc(db, 'conversations/alice_bob/messages/poll1'), { senderId: 'bob', text: 'Q?', createdAt: past() });
        await setDoc(doc(db, 'users/bob/blocked/alice'), { name: 'Alice', blockedAt: past() });
      });
      await assertFails(setDoc(doc(as('alice'), 'conversations/alice_bob/messages/poll1/pollResponses/alice'), { answer: 1 }));
      await assertSucceeds(setDoc(doc(as('bob'), 'conversations/alice_bob/messages/poll1/pollResponses/bob'), { answer: 1 }));
      await assertSucceeds(deleteDoc(doc(as('bob'), 'users/bob/blocked/alice')));
      await assertSucceeds(setDoc(doc(as('alice'), 'conversations/alice_bob/messages/poll1/pollResponses/alice'), { answer: 1 }));
    });

    test('allowNewChats is writable by the owner only, and must be a bool', async () => {
      await assertSucceeds(updateDoc(doc(as('alice'), 'users/alice'), { allowNewChats: false }));
      await assertSucceeds(updateDoc(doc(as('alice'), 'users/alice'), { allowNewChats: true }));
      await assertFails(updateDoc(doc(as('alice'), 'users/alice'), { allowNewChats: 'no' }));
      await assertFails(updateDoc(doc(as('bob'), 'users/alice'), { allowNewChats: false }));
      await assertFails(setDoc(doc(as('newbie'), 'users/newbie'), { fullName: 'N', allowNewChats: 0 }));
      await assertSucceeds(setDoc(doc(as('newbie'), 'users/newbie'), { fullName: 'N', allowNewChats: false }));
    });
  });

  describe('referral fields and wallet are server-only', () => {
    beforeEach(() => seed(async (db) => {
      await setDoc(doc(db, 'users/alice'), { fullName: 'Alice', referredBy: 'carol', referralCode: 'AB2C' });
      await setDoc(doc(db, 'wallets/alice'), { balance: 100 });
      await setDoc(doc(db, 'wallets/alice/transactions/referral_x'), { amount: 100 });
      await setDoc(doc(db, 'withdrawalRequests/w1'), { uid: 'alice', amount: 10000, status: 'pending' });
    }));

    test('profile edits still work, referral fields cannot be set or changed', async () => {
      const db = as('alice');
      await assertSucceeds(updateDoc(doc(db, 'users/alice'), { fullName: 'Alice J.' }));
      await assertFails(updateDoc(doc(db, 'users/alice'), { referredBy: 'mallory' }));
      await assertFails(updateDoc(doc(db, 'users/alice'), { referralCode: 'ZZZZ' }));
      await assertFails(setDoc(doc(as('newbie'), 'users/newbie'), { fullName: 'N', referredBy: 'alice' }));
      await assertSucceeds(setDoc(doc(as('newbie'), 'users/newbie'), { fullName: 'N' }));
    });

    test('owners read their wallet/ledger/requests; nobody writes them', async () => {
      const alice = as('alice');
      await assertSucceeds(getDoc(doc(alice, 'wallets/alice')));
      await assertSucceeds(getDoc(doc(alice, 'wallets/alice/transactions/referral_x')));
      await assertSucceeds(getDoc(doc(alice, 'withdrawalRequests/w1')));
      await assertFails(setDoc(doc(alice, 'wallets/alice'), { balance: 1e9 }));
      await assertFails(updateDoc(doc(alice, 'wallets/alice'), { balance: 1e9 }));
      await assertFails(setDoc(doc(alice, 'wallets/alice/transactions/fake'), { amount: 1e9 }));
      await assertFails(addDoc(collection(alice, 'withdrawalRequests'), { uid: 'alice', amount: 1 }));
      await assertFails(updateDoc(doc(alice, 'withdrawalRequests/w1'), { status: 'paid' }));
      await assertFails(setDoc(doc(alice, 'referralCodes/ZZZZ'), { uid: 'alice' }));
      const bob = as('bob');
      await assertFails(getDoc(doc(bob, 'wallets/alice')));
      await assertFails(getDoc(doc(bob, 'withdrawalRequests/w1')));
    });

    test('admins (admins/{email} doc) can read wallets and requests, still not write', async () => {
      await seed((db) => setDoc(doc(db, 'admins/boss@example.com'), {}));
      const admin = as('boss', 'Boss@Example.com');
      await assertSucceeds(getDoc(doc(admin, 'wallets/alice')));
      await assertSucceeds(getDoc(doc(admin, 'withdrawalRequests/w1')));
      await assertFails(updateDoc(doc(admin, 'wallets/alice'), { balance: 0 }));
    });
  });

  describe('category groups', () => {
    test('readable by users, writable by admins only', async () => {
      await seed((db) => setDoc(doc(db, 'admins/boss@example.com'), {}));
      await assertFails(setDoc(doc(as('alice'), 'categoryGroups/g'), { name: 'X' }));
      await assertSucceeds(setDoc(doc(as('boss', 'boss@example.com'), 'categoryGroups/g'), { name: 'X' }));
      await assertSucceeds(getDoc(doc(as('alice'), 'categoryGroups/g')));
      // An unverified email isn't enough.
      const unverified = env.authenticatedContext('boss2', { email: 'boss@example.com', email_verified: false }).firestore();
      await assertFails(setDoc(doc(unverified, 'categoryGroups/h'), { name: 'Y' }));
    });
  });

  // Feature D — post groups (Topic Collections).
  describe('post groups', () => {
    const groupDoc = () => ({
      name: 'Ndoa',
      nameI18n: { en: 'Marriage' },
      iconCode: 0xe87d,
      colorHex: 0xFF8B2942,
      order: 10,
      isActive: true,
      postIds: ['p2', 'p1'],
      postAddedAt: { p1: serverTimestamp(), p2: serverTimestamp() },
      createdAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    });
    beforeEach(() => seed(async (db) => {
      await setDoc(doc(db, 'admins/boss@example.com'), {});
      await setDoc(doc(db, 'postGroups/existing'), { name: 'Old', order: 0, postIds: ['p1'] });
    }));

    test('any signed-in user can read; signed-out users cannot', async () => {
      await assertSucceeds(getDoc(doc(as('alice'), 'postGroups/existing')));
      await assertFails(getDoc(doc(env.unauthenticatedContext().firestore(), 'postGroups/existing')));
    });

    test('admins create, update (posts, order, active flag) and delete', async () => {
      const admin = as('boss', 'boss@example.com');
      await assertSucceeds(setDoc(doc(admin, 'postGroups/g1'), groupDoc()));
      await assertSucceeds(addDoc(collection(admin, 'postGroups'), groupDoc()));
      await assertSucceeds(updateDoc(doc(admin, 'postGroups/existing'), {
        postIds: ['p3', 'p1'], postAddedAt: { p3: serverTimestamp() }, order: 20, isActive: false, updatedAt: serverTimestamp(),
      }));
      await assertSucceeds(deleteDoc(doc(admin, 'postGroups/existing')));
    });

    test('regular users cannot create, edit, reorder or delete', async () => {
      const alice = as('alice');
      await assertFails(setDoc(doc(alice, 'postGroups/g1'), groupDoc()));
      await assertFails(updateDoc(doc(alice, 'postGroups/existing'), { postIds: ['mine'] }));
      await assertFails(updateDoc(doc(alice, 'postGroups/existing'), { order: -1 }));
      await assertFails(deleteDoc(doc(alice, 'postGroups/existing')));
    });

    test('an unverified admin email is not enough', async () => {
      const unverified = env.authenticatedContext('boss2', { email: 'boss@example.com', email_verified: false }).firestore();
      await assertFails(setDoc(doc(unverified, 'postGroups/g2'), groupDoc()));
      await assertFails(updateDoc(doc(unverified, 'postGroups/existing'), { isActive: false }));
    });
  });

  describe('subcategory feeds', () => {
    test('anyone signed in posts; links are group-only; authors delete', async () => {
      const db = as('alice');
      const post = { authorId: 'alice', authorName: 'A', text: 'hello', createdAt: serverTimestamp(), attachments: [] };
      await assertSucceeds(setDoc(doc(db, 'subcategoryFeeds/c1/posts/p1'), post));
      await assertFails(setDoc(doc(db, 'subcategoryFeeds/c1/posts/p2'), { ...post, links: ['https://x.y'] }));
      await assertFails(setDoc(doc(db, 'subcategoryFeeds/c1/posts/p3'), { ...post, authorId: 'bob' }));
      await assertFails(setDoc(doc(db, 'subcategoryFeeds/c1/posts/p4'), { ...post, likeCount: 99 }));
      await assertFails(deleteDoc(doc(as('bob'), 'subcategoryFeeds/c1/posts/p1')));
      await assertSucceeds(addDoc(collection(as('bob'), 'subcategoryFeeds/c1/messages'), {
        senderId: 'bob', senderName: 'B', text: 'hi all', createdAt: serverTimestamp(),
      }));
      await assertSucceeds(deleteDoc(doc(db, 'subcategoryFeeds/c1/posts/p1')));
    });
  });

  describe('user groups', () => {
    async function createGroup(ownerDb, ownerUid, id = 'g1') {
      const batch = writeBatch(ownerDb);
      batch.set(doc(ownerDb, `userGroups/${id}`), {
        subcategoryId: 'c1', name: 'Readers', description: '', ownerId: ownerUid, ownerName: 'O',
        createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
      });
      batch.set(doc(ownerDb, `userGroups/${id}/members/${ownerUid}`), {
        name: 'O', role: 'owner', joinedAt: serverTimestamp(),
      });
      return batch.commit();
    }
    const post = (uid) => ({ authorId: uid, authorName: uid, text: 'hi', createdAt: serverTimestamp(), links: ['https://example.com'] });

    test('create group with owner membership; no fake owners, no memberCount', async () => {
      await assertSucceeds(createGroup(as('owner'), 'owner'));
      // Claiming ownership of an existing group is refused.
      await assertFails(setDoc(doc(as('bob'), 'userGroups/g1/members/bob'), { name: 'B', role: 'owner', joinedAt: serverTimestamp() }));
      await assertFails(setDoc(doc(as('bob'), 'userGroups/g2'), {
        subcategoryId: 'c1', name: 'X', ownerId: 'bob', memberCount: 1000, createdAt: serverTimestamp(),
      }));
      await assertFails(setDoc(doc(as('bob'), 'userGroups/g3'), { subcategoryId: 'c1', name: 'X', ownerId: 'owner' }));
    });

    test('only members post and read; owner moderates; removed members cannot rejoin', async () => {
      const owner = as('owner');
      await createGroup(owner, 'owner');
      const bob = as('bob');
      const carol = as('carol');

      await assertFails(setDoc(doc(bob, 'userGroups/g1/posts/p1'), post('bob')));
      await assertFails(getDoc(doc(bob, 'userGroups/g1/posts/any')));

      await assertSucceeds(setDoc(doc(bob, 'userGroups/g1/members/bob'), { name: 'B', role: 'member', joinedAt: serverTimestamp() }));
      await assertSucceeds(setDoc(doc(bob, 'userGroups/g1/posts/p1'), post('bob')));
      await assertSucceeds(addDoc(collection(bob, 'userGroups/g1/messages'), { senderId: 'bob', text: 'yo', createdAt: serverTimestamp() }));
      // Joining for someone else is refused.
      await assertFails(setDoc(doc(bob, 'userGroups/g1/members/carol'), { name: 'C', role: 'member', joinedAt: serverTimestamp() }));

      await assertSucceeds(setDoc(doc(carol, 'userGroups/g1/members/carol'), { name: 'C', role: 'member', joinedAt: serverTimestamp() }));
      await assertFails(deleteDoc(doc(carol, 'userGroups/g1/posts/p1')));     // not author, not owner
      await assertFails(deleteDoc(doc(carol, 'userGroups/g1/members/bob')));  // not owner
      await assertSucceeds(deleteDoc(doc(owner, 'userGroups/g1/posts/p1')));  // owner removes post

      // Owner removes Bob (member delete + ban); Bob can't come back.
      const batch = writeBatch(owner);
      batch.delete(doc(owner, 'userGroups/g1/members/bob'));
      batch.set(doc(owner, 'userGroups/g1/bans/bob'), { bannedBy: 'owner', bannedAt: serverTimestamp() });
      await assertSucceeds(batch.commit());
      await assertFails(setDoc(doc(bob, 'userGroups/g1/members/bob'), { name: 'B', role: 'member', joinedAt: serverTimestamp() }));

      // Members leave; the owner can't leave (deletes the group instead).
      await assertSucceeds(deleteDoc(doc(carol, 'userGroups/g1/members/carol')));
      await assertFails(deleteDoc(doc(owner, 'userGroups/g1/members/owner')));
      await assertFails(updateDoc(doc(carol, 'userGroups/g1'), { name: 'Hijacked' }));
      await assertSucceeds(updateDoc(doc(owner, 'userGroups/g1'), { name: 'Renamed', updatedAt: serverTimestamp() }));
      await assertFails(deleteDoc(doc(carol, 'userGroups/g1')));
      await assertSucceeds(deleteDoc(doc(owner, 'userGroups/g1')));
    });

    test('admins can read and delete any group content', async () => {
      await seed((db) => setDoc(doc(db, 'admins/boss@example.com'), {}));
      await createGroup(as('owner'), 'owner');
      await seed((db) => setDoc(doc(db, 'userGroups/g1/posts/p9'), { authorId: 'owner', text: 'x' }));
      const admin = as('boss', 'boss@example.com');
      await assertSucceeds(getDoc(doc(admin, 'userGroups/g1/posts/p9')));
      await assertSucceeds(deleteDoc(doc(admin, 'userGroups/g1/posts/p9')));
      await assertSucceeds(deleteDoc(doc(admin, 'userGroups/g1')));
    });
  });

  // Feature C (category group unread counts): userGroups/{g}.memberUids and
  // .lastActivityAt are written only by Cloud Functions; the app queries
  // `memberUids array-contains me` and, per group, new posts/messages.
  describe('user group unread-badge fields are server-only', () => {
    const assert = require('node:assert/strict');
    const { query, where, getDocs, arrayUnion } = require('firebase/firestore');
    const groupData = {
      subcategoryId: 'c1', name: 'Readers', description: '', ownerId: 'owner', ownerName: 'O',
      createdAt: Timestamp.now(), updatedAt: Timestamp.now(),
    };

    beforeEach(() => seed(async (db) => {
      await setDoc(doc(db, 'userGroups/g1'), {
        ...groupData, memberCount: 2, memberUids: ['owner', 'bob'], lastActivityAt: Timestamp.now(),
      });
      await setDoc(doc(db, 'userGroups/g1/members/owner'), { name: 'O', role: 'owner', joinedAt: Timestamp.now() });
      await setDoc(doc(db, 'userGroups/g1/members/bob'), { name: 'B', role: 'member', joinedAt: Timestamp.now() });
      await setDoc(doc(db, 'userGroups/g1/posts/p1'), { authorId: 'owner', text: 'x', createdAt: Timestamp.now() });
    }));

    test('a group cannot be created with memberUids or lastActivityAt', async () => {
      const db = as('carol');
      const batchWith = (extra) => {
        const batch = writeBatch(db);
        batch.set(doc(db, 'userGroups/g2'), {
          ...groupData, ownerId: 'carol', createdAt: serverTimestamp(), updatedAt: serverTimestamp(), ...extra,
        });
        batch.set(doc(db, 'userGroups/g2/members/carol'), { name: 'C', role: 'owner', joinedAt: serverTimestamp() });
        return batch.commit();
      };
      await assertFails(batchWith({ memberUids: ['carol'] }));
      await assertFails(batchWith({ lastActivityAt: serverTimestamp() }));
      await assertSucceeds(batchWith({}));
    });

    test('the owner cannot change them; ordinary edits still work on a doc that has them', async () => {
      const owner = as('owner');
      await assertFails(updateDoc(doc(owner, 'userGroups/g1'), { memberUids: ['owner', 'bob', 'mallory'] }));
      await assertFails(updateDoc(doc(owner, 'userGroups/g1'), { memberUids: arrayUnion('mallory') }));
      await assertFails(updateDoc(doc(owner, 'userGroups/g1'), { lastActivityAt: serverTimestamp() }));
      await assertFails(updateDoc(doc(owner, 'userGroups/g1'), {
        name: 'Renamed', updatedAt: serverTimestamp(), lastActivityAt: serverTimestamp(),
      }));
      await assertSucceeds(updateDoc(doc(owner, 'userGroups/g1'), { name: 'Renamed', updatedAt: serverTimestamp() }));
    });

    test('members and outsiders cannot add themselves to memberUids', async () => {
      await assertFails(updateDoc(doc(as('bob'), 'userGroups/g1'), { memberUids: arrayUnion('bob') }));
      await assertFails(updateDoc(doc(as('mallory'), 'userGroups/g1'), { memberUids: arrayUnion('mallory') }));
    });

    test('signed-in users can run the "groups I am in" query; signed-out cannot', async () => {
      const snap = await assertSucceeds(getDocs(query(collection(as('bob'), 'userGroups'), where('memberUids', 'array-contains', 'bob'))));
      assert.deepEqual(snap.docs.map((d) => d.id), ['g1']);
      await assertFails(getDocs(query(collection(env.unauthenticatedContext().firestore(), 'userGroups'),
        where('memberUids', 'array-contains', 'bob'))));
    });

    test('only members can run the per-group "new since" queries', async () => {
      const since = Timestamp.fromMillis(0);
      const newPosts = (db) => getDocs(query(collection(db, 'userGroups/g1/posts'), where('createdAt', '>', since)));
      const newMessages = (db) => getDocs(query(collection(db, 'userGroups/g1/messages'), where('createdAt', '>', since)));
      await assertSucceeds(newPosts(as('bob')));
      await assertSucceeds(newMessages(as('bob')));
      await assertFails(newPosts(as('mallory')));
      await assertFails(newMessages(as('mallory')));
    });

    // The badge counts items with createdAt newer than "last opened": a
    // client-chosen (future) createdAt would make a badge that never clears.
    test('group posts/messages must carry the server time as createdAt, fixed afterwards', async () => {
      const bob = as('bob');
      const future = Timestamp.fromDate(new Date('2030-01-01'));
      const msg = { senderId: 'bob', senderName: 'B', text: 'hi' };
      const post = { authorId: 'bob', authorName: 'B', text: 'hi' };
      await assertFails(addDoc(collection(bob, 'userGroups/g1/messages'), { ...msg, createdAt: future }));
      await assertFails(addDoc(collection(bob, 'userGroups/g1/messages'), msg)); // missing
      await assertSucceeds(addDoc(collection(bob, 'userGroups/g1/messages'), { ...msg, createdAt: serverTimestamp() }));
      await assertFails(setDoc(doc(bob, 'userGroups/g1/posts/p2'), { ...post, createdAt: future }));
      await assertSucceeds(setDoc(doc(bob, 'userGroups/g1/posts/p2'), { ...post, createdAt: serverTimestamp() }));
      await assertFails(updateDoc(doc(bob, 'userGroups/g1/posts/p2'), { createdAt: future }));
      await assertSucceeds(updateDoc(doc(bob, 'userGroups/g1/posts/p2'), { text: 'edited' }));
    });
  });

  // Feature A: categories carry an optional display `order`, written by the
  // admin dashboard (categories are writable by any signed-in user today —
  // unchanged), and updated without touching other fields.
  describe('category display order', () => {
    test('order can be set and removed by a signed-in admin; not signed out', async () => {
      await seed((db) => setDoc(doc(db, 'categories/c1'), { name: 'X', nameI18n: { en: 'X' } }));
      const admin = as('boss', 'boss@example.com');
      await assertSucceeds(updateDoc(doc(admin, 'categories/c1'), { order: 10 }));
      const { deleteField } = require('firebase/firestore');
      await assertSucceeds(updateDoc(doc(admin, 'categories/c1'), { order: deleteField() }));
      await assertFails(updateDoc(doc(env.unauthenticatedContext().firestore(), 'categories/c1'), { order: 20 }));
    });
  });
});
