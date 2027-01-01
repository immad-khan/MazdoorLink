// Server-side CNIC OCR verification for MazdoorLink.
//
// Why server-side:
//  - A model/API key shipped inside the APK can be removed or faked.
//  - Google Cloud Vision reads both English and Urdu (Pakistani CNICs
//    are bilingual), and costs ~$1.50 / 1,000 images.
//  - Failed uploads are deleted from Cloudinary immediately, so junk
//    never consumes storage.
//
// OCR proves the *text structure* of a CNIC and that the 13-digit
// number matches the one the applicant typed. It cannot prove the
// card is genuine — admin review in admin_worker_registrations_tab.dart
// remains the final authority.

const crypto = require('crypto');
const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { onDocumentUpdated } = require('firebase-functions/v2/firestore');
const { defineSecret } = require('firebase-functions/params');
const { FieldValue, getFirestore } = require('firebase-admin/firestore');
const vision = require('@google-cloud/vision');

const CLOUD_NAME = 'b0vhqrfm';
const CLOUDINARY_API_KEY = '657242695212519';
const cloudinarySecret = defineSecret('CLOUDINARY_API_SECRET');

const visionClient = new vision.ImageAnnotatorClient();

const URDU_DIGITS = ['۰', '۱', '۲', '۳', '۴', '۵', '۶', '۷', '۸', '۹'];
const ARABIC_DIGITS = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];

const STRONG_SIGNALS = [
  ['islamic republic of pakistan', 'Islamic Republic of Pakistan'],
  ['اسلامی جمہوریہ پاکستان', 'اسلامی جمہوریہ پاکستان'],
  ['national identity card', 'National Identity Card'],
  ['قومی شناختی کارڈ', 'قومی شناختی کارڈ'],
  ['identity card', 'Identity Card'],
  ['شناختی کارڈ', 'شناختی کارڈ'],
  ['پاکستان', 'پاکستان'],
];

const MEDIUM_SIGNALS = [
  ['cnic', 'CNIC'],
  ['date of birth', 'Date of Birth'],
  ['تاریخ پیدائش', 'تاریخ پیدائش'],
  ['date of issue', 'Issue Date'],
  ['issue date', 'Issue Date'],
  ['تاریخ اجراء', 'تاریخ اجراء'],
  ['date of expiry', 'Expiry Date'],
  ['expiry date', 'Expiry Date'],
  ['تاریخ ختم', 'تاریخ ختم'],
  ['father', "Father's Name"],
  ['والد', 'والد کا نام'],
  ['gender', 'Gender'],
  ['جنس', 'جنس'],
  ['serial no', 'Serial No'],
  ['سیریل', 'سیریل نمبر'],
];

const OTHER_DOCUMENT_SIGNALS = [
  ['passport', 'passport'],
  ['driving licence', 'driving licence'],
  ['driving license', 'driving licence'],
  ['utility bill', 'utility bill'],
  ['electricity bill', 'electricity bill'],
  ['bank statement', 'bank statement'],
  ['student id', 'student ID'],
];

function toAsciiDigits(text) {
  let out = String(text || '');
  URDU_DIGITS.forEach((d, i) => { out = out.split(d).join(String(i)); });
  ARABIC_DIGITS.forEach((d, i) => { out = out.split(d).join(String(i)); });
  return out;
}

/// Finds 13-digit numbers allowing spaces/dashes like "35202-1234567-1".
function extractCnicCandidates(text) {
  const ascii = toAsciiDigits(text);
  // Separators are limited to spaces/dashes/dots (never newlines), so
  // numbers from different lines are never concatenated into a fake CNIC.
  const matches = ascii.match(/(?<!\d)(?:\d[ \-_.]?){13}(?!\d)/g) || [];
  return [...new Set(matches.map((m) => m.replace(/\D/g, '')).filter((d) => d.length === 13))];
}

/// Pure function — unit-testable without Vision or Firebase.
function evaluateCnicOcr(text, { side = 'front', expectedCnicNumber = '' } = {}) {
  const raw = String(text || '').trim();
  const normalized = toAsciiDigits(raw).toLowerCase();

  if (raw.length < 12) {
    return {
      ok: false,
      status: 'failed',
      code: 'no_text',
      reason: 'Could not read any text. Retake the photo in good light.',
      confidence: 0,
      detectedNumber: null,
      signals: [],
    };
  }

  const signals = new Set();
  let strong = 0;
  let medium = 0;
  for (const [needle, label] of STRONG_SIGNALS) {
    if (normalized.includes(needle)) {
      signals.add(label);
      strong += 1;
    }
  }
  for (const [needle, label] of MEDIUM_SIGNALS) {
    if (normalized.includes(needle)) {
      signals.add(label);
      medium += 1;
    }
  }

  const otherDoc = OTHER_DOCUMENT_SIGNALS.find(([needle]) => normalized.includes(needle));
  if (otherDoc && strong === 0 && medium < 2) {
    return {
      ok: false,
      status: 'failed',
      code: 'wrong_document',
      reason: `This looks like a ${otherDoc[1]}, not a CNIC. Please upload your CNIC.`,
      confidence: 0.1,
      detectedNumber: null,
      signals: [...signals],
    };
  }

  const candidates = extractCnicCandidates(raw);
  const expected = toAsciiDigits(expectedCnicNumber).replace(/\D/g, '');
  const detectedNumber =
    (expected.length === 13 && candidates.includes(expected) ? expected : null) ||
    candidates[0] ||
    null;

  if (candidates.length === 0) {
    return {
      ok: false,
      status: 'failed',
      code: 'no_cnic_number',
      reason: 'No 13-digit CNIC number found. Upload a clear photo of the CNIC card.',
      confidence: 0.15,
      detectedNumber: null,
      signals: [...signals],
    };
  }

  if (expected.length === 13 && !candidates.includes(expected)) {
    return {
      ok: false,
      status: 'failed',
      code: 'number_mismatch',
      reason: 'The CNIC number in the photo does not match the number you entered.',
      confidence: 0.2,
      detectedNumber,
      signals: [...signals],
    };
  }

  if (strong < 1 && medium < 3) {
    return {
      ok: false,
      status: 'failed',
      code: 'not_a_cnic',
      reason: 'This image does not look like a Pakistani CNIC. Upload the front and back of your card.',
      confidence: 0.25,
      detectedNumber,
      signals: [...signals],
    };
  }

  if (strong + medium < 2) {
    return {
      ok: false,
      status: 'failed',
      code: 'insufficient_signals',
      reason: 'Could not confirm CNIC text. Retake the photo so the whole card is visible.',
      confidence: 0.4,
      detectedNumber,
      signals: [...signals],
    };
  }

  const confidence = Math.min(0.99, 0.55 + 0.08 * (strong + medium) + (expected.length === 13 ? 0.12 : 0));
  return {
    ok: true,
    status: 'passed',
    code: 'cnic_detected',
    reason: `CNIC ${side} verified by OCR${expected.length === 13 ? ' (number matches)' : ''}.`,
    confidence: Number(confidence.toFixed(2)),
    detectedNumber,
    signals: [...signals],
  };
}

/// Only Cloudinary URLs in our account and in the CNIC folder may be
/// fetched/deleted — prevents SSRF and cross-folder deletion.
function parseCnicPublicId(url) {
  if (typeof url !== 'string') return null;
  let parsed;
  try {
    parsed = new URL(url);
  } catch {
    return null;
  }
  if (parsed.protocol !== 'https:' || parsed.hostname !== 'res.cloudinary.com') return null;
  const prefix = `/${CLOUD_NAME}/image/upload`;
  if (parsed.pathname !== prefix && !parsed.pathname.startsWith(`${prefix}/`)) return null;
  const tail = parsed.pathname.slice(prefix.length).replace(/^\//, '');
  const parts = tail.split('/').filter((s) => s && !s.includes(',') && !/^v\d+$/.test(s));
  if (!parts.join('/').startsWith('mazdoorlink/cnic/')) return null;
  return parts.join('/').replace(/\.[^.]+$/, '');
}

async function runVisionOcr(buffer) {
  const [result] = await visionClient.documentTextDetection({
    image: { content: buffer },
    imageContext: { languageHints: ['en', 'ur'] },
  });
  return result.fullTextAnnotation?.text || result.textAnnotations?.[0]?.description || '';
}

async function deleteCloudinaryAsset(publicId) {
  const secret = process.env.CLOUDINARY_API_SECRET || '';
  if (!secret) {
    console.warn('CLOUDINARY_API_SECRET not set; skipped deleting rejected asset', publicId);
    return false;
  }
  const timestamp = Math.floor(Date.now() / 1000);
  const signature = crypto
    .createHash('sha1')
    .update(`public_id=${publicId}&timestamp=${timestamp}${secret}`)
    .digest('hex');
  const body = new URLSearchParams({
    api_key: CLOUDINARY_API_KEY,
    public_id: publicId,
    timestamp: String(timestamp),
    signature,
  });
  const res = await fetch(`https://api.cloudinary.com/v1_1/${CLOUD_NAME}/image/destroy`, {
    method: 'POST',
    body,
    signal: AbortSignal.timeout(8000),
  });
  return res.ok;
}

async function verifyImageUrl(url, { side, expectedCnicNumber = '' }) {
  const publicId = parseCnicPublicId(url);
  if (!publicId) {
    return {
      ok: false,
      status: 'failed',
      code: 'invalid_url',
      reason: 'Not a valid MazdoorLink CNIC image.',
      confidence: 0,
      detectedNumber: null,
      signals: [],
      publicId: null,
    };
  }

  const response = await fetch(url, { signal: AbortSignal.timeout(10000) });
  if (!response.ok) throw new Error(`Cloudinary fetch failed: ${response.status}`);
  const buffer = Buffer.from(await response.arrayBuffer());
  if (buffer.length < 100 || buffer.length > 2 * 1024 * 1024) {
    throw new Error('CNIC image size out of range');
  }

  const text = await runVisionOcr(buffer);
  const result = evaluateCnicOcr(text, { side, expectedCnicNumber });
  if (!result.ok) await deleteCloudinaryAsset(publicId);
  return { ...result, publicId };
}

/// Callable used by logged-in workers for immediate feedback before
/// submitting re-verification or profile changes. Signed-in + rate limited.
exports.verifyCnicImage = onCall(
  {
    cors: true,
    secrets: [cloudinarySecret],
    timeoutSeconds: 60,
    memory: '512MiB',
  },
  async (request) => {
    if (!request.auth) {
      throw new HttpsError('unauthenticated', 'Sign in to verify your CNIC.');
    }
    const uid = request.auth.uid;
    const db = getFirestore();

    const allowed = await db.runTransaction(async (tx) => {
      const ref = db.collection('cnicOcrRateLimits').doc(uid);
      const snap = await tx.get(ref);
      const data = snap.exists ? snap.data() : {};
      const start = data.windowStart?.toMillis?.() || 0;
      const count = Date.now() - start < 10 * 60 * 1000 ? data.count || 0 : 0;
      if (count >= 12) return false;
      tx.set(ref, { count: count + 1, windowStart: FieldValue.serverTimestamp() }, { merge: true });
      return true;
    });
    if (!allowed) {
      throw new HttpsError('resource-exhausted', 'Too many CNIC checks. Please try again later.');
    }

    const { imageUrl, side = 'front', cnicNumber } = request.data || {};
    const s = side === 'back' ? 'back' : 'front';
    let expected = String(cnicNumber || '').replace(/\D/g, '');
    if (expected.length !== 13) {
      const userSnap = await db.collection('users').doc(uid).get();
      expected = String(userSnap.data()?.cnicNumber || '').replace(/\D/g, '');
    }

    let result;
    try {
      result = await verifyImageUrl(imageUrl, { side: s, expectedCnicNumber: expected });
    } catch (err) {
      console.error('verifyCnicImage error:', err);
      throw new HttpsError('internal', 'Could not read the CNIC image. Please try again.');
    }

    await db.collection('users').doc(uid).collection('cnicChecks').doc(s).set({
      ...result,
      imageUrl,
      checkedAt: FieldValue.serverTimestamp(),
      source: 'callable',
    });
    return result;
  },
);

/// Authoritative, bypass-proof check: runs automatically whenever any
/// screen writes a new idFrontUrl / idBackUrl on users/{uid}, including
/// initial signup (where the user is not authenticated at upload time).
exports.reviewSubmittedCnicImages = onDocumentUpdated(
  {
    document: 'users/{uid}',
    secrets: [cloudinarySecret],
    timeoutSeconds: 120,
    memory: '512MiB',
  },
  async (event) => {
    const before = event.data?.before?.data() || {};
    const after = event.data?.after?.data() || {};
    const uid = event.params.uid;
    const sides = [
      ['front', 'idFrontUrl'],
      ['back', 'idBackUrl'],
    ];
    const changed = sides.filter(([, field]) => after[field] && after[field] !== before[field]);
    if (changed.length === 0) return;

    const db = getFirestore();
    const expected = String(after.cnicNumber || '').replace(/\D/g, '');
    const statuses = {};

    for (const [side, field] of changed) {
      const url = after[field];
      try {
        const result = await verifyImageUrl(url, { side, expectedCnicNumber: expected });
        await db.collection('users').doc(uid).collection('cnicChecks').doc(side).set({
          ...result,
          imageUrl: url,
          checkedAt: FieldValue.serverTimestamp(),
          source: 'trigger',
        });
        if (!result.ok) {
          console.warn(`Rejected CNIC ${side} for ${uid}: ${result.code}`);
        }
        statuses[side] = result.ok ? 'passed' : 'failed';
      } catch (err) {
        console.error(`CNIC OCR trigger error for ${uid} (${side}):`, err);
        statuses[side] = 'needs_review';
      }
    }

    // Advisory summary for quick reads; the cnicChecks subcollection is
    // the authoritative source (server-only writes).
    const values = Object.values(statuses);
    const summary = values.every((s) => s === 'passed')
      ? 'passed'
      : values.includes('needs_review')
        ? 'needs_review'
        : 'failed';
    if (after.cnicOcrStatus !== summary) {
      await db.collection('users').doc(uid).update({
        cnicOcrStatus: summary,
        cnicOcrCheckedAt: FieldValue.serverTimestamp(),
      });
    }
  },
);

Object.assign(module.exports, {
  evaluateCnicOcr,
  extractCnicCandidates,
  toAsciiDigits,
  parseCnicPublicId,
});
