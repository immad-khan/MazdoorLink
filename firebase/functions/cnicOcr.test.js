const { test } = require('node:test');
const assert = require('node:assert/strict');
const {
  evaluateCnicOcr,
  extractCnicCandidates,
  toAsciiDigits,
  parseCnicPublicId,
} = require('./cnicOcr');

const FRONT_TEXT = `ISLAMIC REPUBLIC OF PAKISTAN
National Identity Card
CNIC No: 35202-1234567-1
Name: Ali Khan
Father's Name: Hassan Khan
Gender: M
Date of Birth: 15.03.1995`;
const BACK_TEXT = `Islamic Republic of Pakistan
Identity Card
Issue Date: 12.01.2020
Expiry Date: 12.01.2030
Serial No: A1234567
35202-1234567-1`;

test('normalizes Urdu and Arabic-Indic digits', () => {
  assert.equal(toAsciiDigits('۳۵۲۰۲-۱۲۳۴۵۶۷-۱'), '35202-1234567-1');
  assert.equal(toAsciiDigits('٣٥٢٠٢-١٢٣٤٥٦٧-١'), '35202-1234567-1');
});

test('extracts CNIC number with dashes or spaces', () => {
  assert.deepEqual(extractCnicCandidates(FRONT_TEXT), ['3520212345671']);
  assert.deepEqual(extractCnicCandidates('number ۳۵۲۰۲ ۱۲۳۴۵۶۷ ۱ ok'), ['3520212345671']);
});

test('accepts genuine-looking CNIC front and back with matching number', () => {
  const front = evaluateCnicOcr(FRONT_TEXT, {
    side: 'front',
    expectedCnicNumber: '35202-1234567-1',
  });
  assert.equal(front.ok, true, front.reason);
  assert.equal(front.detectedNumber, '3520212345671');
  assert.ok(front.signals.includes('Islamic Republic of Pakistan'));

  const back = evaluateCnicOcr(BACK_TEXT, {
    side: 'back',
    expectedCnicNumber: '3520212345671',
  });
  assert.equal(back.ok, true, back.reason);
});

test('accepts Urdu CNIC text', () => {
  const result = evaluateCnicOcr(
    'اسلامی جمہوریہ پاکستان شناختی کارڈ نمبر ۳۵۲۰۲-۱۲۳۴۵۶۷-۱ تاریخ پیدائش والد کا نام',
    { side: 'front', expectedCnicNumber: '3520212345671' },
  );
  assert.equal(result.ok, true, result.reason);
});

test('rejects a random photo with no text', () => {
  const result = evaluateCnicOcr('A beautiful sunset over the mountains', {
    expectedCnicNumber: '3520212345671',
  });
  assert.equal(result.ok, false);
  assert.equal(result.code, 'no_cnic_number');
});

test('rejects a blank or unreadable photo', () => {
  assert.equal(evaluateCnicOcr('').code, 'no_text');
  assert.equal(evaluateCnicOcr('...').code, 'no_text');
});

test('rejects another document such as a passport or utility bill', () => {
  const result = evaluateCnicOcr('PASSPORT REPUBLIC OF PAKISTAN Passport No 3520212345671', {
    expectedCnicNumber: '3520212345671',
  });
  assert.equal(result.ok, false);
  assert.equal(result.code, 'wrong_document');
});

test('rejects a CNIC with a different number than the one entered at signup', () => {
  const result = evaluateCnicOcr(FRONT_TEXT, {
    expectedCnicNumber: '61101-7654321-9',
  });
  assert.equal(result.ok, false);
  assert.equal(result.code, 'number_mismatch');
});

test('rejects a 13-digit number pasted on a plain image', () => {
  const result = evaluateCnicOcr('35202-1234567-1', {
    expectedCnicNumber: '3520212345671',
  });
  assert.equal(result.ok, false);
  assert.equal(result.code, 'not_a_cnic');
});

test('parseCnicPublicId accepts our Cloudinary CNIC URLs and rejects others', () => {
  assert.equal(
    parseCnicPublicId(
      'https://res.cloudinary.com/b0vhqrfm/image/upload/w_1600,q_auto,f_jpg/v1700000000/mazdoorlink/cnic/abc123.jpg',
    ),
    'mazdoorlink/cnic/abc123',
  );
  assert.equal(
    parseCnicPublicId('https://res.cloudinary.com/b0vhqrfm/image/upload/mazdoorlink/profile/abc.png'),
    null,
  );
  assert.equal(
    parseCnicPublicId('https://evil.example.com/mazdoorlink/cnic/abc.jpg'),
    null,
  );
  assert.equal(parseCnicPublicId('not a url'), null);
});
