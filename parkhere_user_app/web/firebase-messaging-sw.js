/* Firebase Messaging worker for Chrome/Web Push. */
importScripts('https://www.gstatic.com/firebasejs/11.0.2/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/11.0.2/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'AIzaSyBUur0ELh83PpmAdPCLq5RCJbejqZGl6uM',
  authDomain: 'servicehubstore.firebaseapp.com',
  projectId: 'servicehubstore',
  storageBucket: 'servicehubstore.firebasestorage.app',
  messagingSenderId: '1072257967539',
  appId: '1:1072257967539:web:2c502778af748c210d17c6',
});

firebase.messaging();
