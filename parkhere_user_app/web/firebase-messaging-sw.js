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

const messaging = firebase.messaging();

// FCM does not display data/notification messages while the browser tab is
// active unless the service worker handles the background event explicitly.
// This keeps notifications visible when the app is minimized or the tab is
// closed; the in-app inbox remains the source of truth after login.
messaging.onBackgroundMessage((payload) => {
  const notification = payload.notification || {};
  const title = notification.title || 'ServiceHub';
  const body = notification.body || 'Você tem uma nova atualização.';
  self.registration.showNotification(title, {
    body,
    icon: '/icons/Icon-192.png',
    data: payload.data || {},
  });
});
