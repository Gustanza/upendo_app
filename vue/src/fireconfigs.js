import { initializeApp } from "firebase/app";
import { getFirestore, connectFirestoreEmulator } from "firebase/firestore";
import { getAuth, connectAuthEmulator } from "firebase/auth";
import { getStorage, connectStorageEmulator } from "firebase/storage";
import { getFunctions, connectFunctionsEmulator } from "firebase/functions";

const firebaseConfig = {
    apiKey: "AIzaSyBBQf0DbEAOtFZk7paGD6hJymcbw83TH4o",
    authDomain: "moyoapptanzania-cf0e7.firebaseapp.com",
    // Overridable so the emulator can run under a demo-* project id (which
    // can never reach production); defaults to the real project.
    projectId: import.meta.env.VITE_FIREBASE_PROJECT_ID || "moyoapptanzania-cf0e7",
    storageBucket: "moyoapptanzania-cf0e7.firebasestorage.app",
    messagingSenderId: "630293487516",
    appId: "1:630293487516:web:7be24738f3212f60653259",
    measurementId: "G-VT1BP2PSZT"
};

const app = initializeApp(firebaseConfig);
export const db   = getFirestore(app);
export const auth = getAuth(app);
export const storage   = getStorage(app);
// Same default region (us-central1) as the deployed Cloud Functions.
export const functions = getFunctions(app);

// Opt-in: point the dashboard at the local Firebase emulators
// (`firebase emulators:start`, ports from firebase.json) by setting
// VITE_USE_FIREBASE_EMULATOR=true in .env.development.local (dev server only). Off by default. Google
// sign-in still works — the auth emulator shows a fake account picker.
// DEV-only so a flag left in an env file can never ship in `vite build`.
if (import.meta.env.DEV && import.meta.env.VITE_USE_FIREBASE_EMULATOR === "true") {
    connectAuthEmulator(auth, "http://127.0.0.1:9099", { disableWarnings: true });
    connectFirestoreEmulator(db, "127.0.0.1", 8080);
    connectStorageEmulator(storage, "127.0.0.1", 9199);
    connectFunctionsEmulator(functions, "127.0.0.1", 5001);
    console.info("[firebase] Using local emulators (auth 9099, firestore 8080, storage 9199, functions 5001)");
}
