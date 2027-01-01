// FCM delivery for MazdoorLink chat.
//
// Triggered whenever a message is created in a conversation. Sends a push
// notification to the *other* participant using their saved FCM token.
//
// Deploy with:  firebase deploy --only functions
// (requires firebase-tools: `npm i -g firebase-tools`, then `firebase login`)

const { onDocumentCreated } = require('firebase-functions/v2/firestore');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { initializeApp } = require('firebase-admin/app');
const { FieldValue, getFirestore } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');
const nodemailer = require('nodemailer');

initializeApp();

// Server-side CNIC OCR verification (Google Cloud Vision).
const { verifyCnicImage, reviewSubmittedCnicImages } = require('./cnicOcr');
exports.verifyCnicImage = verifyCnicImage;
exports.reviewSubmittedCnicImages = reviewSubmittedCnicImages;

// ─── Gmail SMTP credentials ────────────────────────────────────────────────
const GMAIL_USER = 'immadonline702@gmail.com';
const GMAIL_PASS = 'cmow ikby ocny giez';

const transporter = nodemailer.createTransport({
  service: 'gmail',
  auth: {
    user: GMAIL_USER,
    pass: GMAIL_PASS,
  },
});

// ─── sendEmail callable ────────────────────────────────────────────────────
// Called from Flutter via HTTP POST.
// Body: { to: string, subject: string, text: string }
exports.sendEmail = onCall(
  { cors: true },
  async (request) => {
    const { to, subject, text } = request.data;

    if (!to || !subject || !text) {
      throw new HttpsError('invalid-argument', 'to, subject and text are required');
    }

    try {
      await transporter.sendMail({
        from: `"Mazdoorlink" <${GMAIL_USER}>`,
        to,
        subject,
        text,
      });
      return { success: true };
    } catch (err) {
      console.error('sendEmail error:', err);
      throw new HttpsError('internal', 'Failed to send email: ' + err.message);
    }
  }
);

// ─── FCM chat notifications ────────────────────────────────────────────────
exports.sendMessageNotification = onDocumentCreated(
  'conversations/{conversationId}/messages/{messageId}',
  async (event) => {
    const msg = event.data.data();
    if (!msg || !msg.text) return;

    const senderId = msg.senderId || '';
    const conversationId = event.params.conversationId;

    const convSnap = await getFirestore()
      .collection('conversations')
      .doc(conversationId)
      .get();
    const conv = convSnap.exists ? convSnap.data() : {};
    const participants = conv.participants || [];
    const recipientId = participants.find((id) => id !== senderId);
    if (!recipientId) return;

    const userSnap = await getFirestore()
      .collection('users')
      .doc(recipientId)
      .get();
    const token = userSnap.exists ? userSnap.data().fcmToken : null;
    if (!token) return;

    const names = conv.participantNames || {};
    const images = conv.participantImages || {};
    const senderName = names[senderId] || 'Worker';
    const senderImage = images[senderId] || '';

    const message = {
      notification: {
        title: senderName,
        body: msg.text,
      },
      data: {
        conversationId,
        otherName: senderName,
        otherImage: senderImage,
        body: msg.text,
      },
      token,
      android: { priority: 'high' },
    };

    await getMessaging().send(message);
  }
);

// Close unanswered worker visit requests after their five-minute response window.
// The worker UI hides requests at the deadline immediately; this scheduled
// cleanup gives customers a durable `expired` status even when nobody is online.
exports.expireUnansweredVisitRequests = onSchedule(
  { schedule: 'every 1 minutes', timeZone: 'UTC', maxInstances: 1 },
  async () => {
    const db = getFirestore();
    const cutoff = new Date(Date.now() - 5 * 60 * 1000);
    const staleRequests = await db
      .collection('visit_requests')
      .where('status', '==', 'requested')
      .where('createdAt', '<=', cutoff)
      .orderBy('createdAt', 'asc')
      .limit(200)
      .get();

    if (staleRequests.empty) return;

    // Re-read each request transactionally so a concurrent accept/cancel is
    // never overwritten by this background expiration pass.
    const results = await Promise.all(staleRequests.docs.map((request) =>
      db.runTransaction(async (transaction) => {
        const current = await transaction.get(request.ref);
        if (!current.exists) return false;
        const data = current.data();
        const createdAt = data.createdAt;
        if (
          data.status !== 'requested' ||
          !createdAt ||
          typeof createdAt.toMillis !== 'function' ||
          createdAt.toMillis() > cutoff.getTime()
        ) {
          return false;
        }

        transaction.update(request.ref, {
          status: 'expired',
          updatedAt: FieldValue.serverTimestamp(),
        });
        return true;
      }),
    ));

    const expiredCount = results.filter(Boolean).length;
    if (expiredCount > 0) {
      console.log(`Expired ${expiredCount} unanswered visit request(s).`);
    }
  },
);
