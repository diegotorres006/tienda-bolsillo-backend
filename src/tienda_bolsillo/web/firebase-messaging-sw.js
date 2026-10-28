importScripts('https://www.gstatic.com/firebasejs/9.22.1/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/9.22.1/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: "AIzaSyDjSNAZ4DIB9tSBaIeoke2Q8KLY0a4PIzM",
  authDomain: "tiendabolsillo-be5ed.firebaseapp.com",
  projectId: "tiendabolsillo-be5ed",
  storageBucket: "tiendabolsillo-be5ed.firebasestorage.app",
  messagingSenderId: "111879413420",
  appId: "1:111879413420:web:39086e84f0b72246178909"
});


const messaging = firebase.messaging();

messaging.onBackgroundMessage(function (payload) {
  console.log("[DEBUG][FCM] Background message received", payload);
  self.registration.showNotification(
    payload.notification.title,
    {
      body: payload.notification.body
    }
  );
});