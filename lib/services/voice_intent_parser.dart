/// Converts common English and Urdu voice commands into a small, explicit set
/// of app intents. This runs locally: no model, training data, or API key is
/// needed for the supported commands.
class VoiceIntentParser {
  const VoiceIntentParser._();

  static Map<String, dynamic> parse(String input, {String role = 'unknown'}) {
    final text = input
        .toLowerCase()
        .replaceAll(RegExp(r'[.,!?؟؛:،]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    if (text.isEmpty) return _unknown();

    bool hasAny(Iterable<String> phrases) =>
        phrases.any((phrase) => text.contains(phrase));

    // Admin dashboard commands are checked before general worker navigation.
    if (role == 'admin') {
      if (hasAny(['complaint', 'complaints', 'شکایت', 'شکایات'])) {
        return {'intent': 'show_complaints'};
      }
      if (hasAny([
        'worker registration',
        'worker registrations',
        'pending workers',
        'show workers',
        'workers tab',
        'ورکر رجسٹریشن',
        'ورکرز',
      ])) {
        return {'intent': 'show_workers'};
      }
      if (hasAny(['show jobs', 'jobs tab', 'job list', 'ملازمتیں'])) {
        return {'intent': 'show_jobs'};
      }
      if (hasAny([
        'statistics',
        'platform stats',
        'analytics',
        'revenue',
        'آمدنی',
        'اعداد و شمار',
      ])) {
        return {'intent': 'show_stats'};
      }
    }

    if (text == 'help' ||
        text == 'commands' ||
        text == 'مدد' ||
        text == 'مدد کریں' ||
        hasAny([
          'کیا کر سکتے',
          'آپ کیا کر سکتے ہیں',
          'کیا بول سکتے ہیں',
          'what can you do',
        ])) {
      return {'intent': 'show_help'};
    }

    if (hasAny([
      'log out',
      'logout',
      'sign out',
      'لاگ آؤٹ',
      'لاگ آوٹ',
      'سائن آؤٹ',
      'اکاؤنٹ سے نکلیں',
      'باہر نکلیں',
    ])) {
      return {'intent': 'logout'};
    }

    if (hasAny([
      'sign up as a worker',
      'register as a worker',
      'worker sign up',
      'ورکر بننا',
      'ورکر کے طور پر رجسٹر',
      'کارکن بننا',
      'مزدور بننا',
    ]) ||
        (role != 'worker' &&
            hasAny([
              'i want to work',
              'میں کام کرنا چاہتا ہوں',
              'میں کام کرنا چاہتی ہوں',
              'مجھے کام چاہیے',
              'میں ورکر بننا چاہتا ہوں',
              'میں ورکر بننا چاہتی ہوں',
              'main kaam karna chahta hun',
              'main kaam karna chahti hun',
              'mein kaam karna chahta hun',
              'mein kaam karna chahti hun',
              'mujhe kaam chahiye',
              'mujhe worker banna hai',
            ]))) {
      return {'intent': 'signup_as_worker'};
    }
    if (hasAny([
      'sign up as a customer',
      'register as a customer',
      'customer sign up',
      'کسٹمر بننا',
      'گاہک بننا',
      'کسٹمر کے طور پر رجسٹر',
    ]) ||
        (role != 'customer' &&
            hasAny([
              'i need a service',
              'مجھے سروس چاہیے',
              'مجھے ورکر چاہیے',
              'مجھے مزدور چاہیے',
              'mujhe service chahiye',
              'mujhe worker chahiye',
            ]))) {
      return {'intent': 'signup_as_customer'};
    }
    if (role == 'worker' && hasAny(['i want to work', 'میں کام کرنا چاہتا ہوں', 'میں کام کرنا چاہتی ہوں'])) {
      return {'intent': 'navigate_home'};
    }
    if (role == 'customer' &&
        hasAny([
          'i need a service',
          'مجھے سروس چاہیے',
          'مجھے ورکر چاہیے',
          'مجھے مزدور چاہیے',
          'mujhe service chahiye',
          'mujhe worker chahiye',
        ])) {
      return {'intent': 'navigate_home'};
    }

    // Role-specific authentication must win before the generic "login" rule.
    // Speech recognition commonly drops the article or joins "log in" into
    // "login", so accept both forms and the common Urdu/Roman Urdu variants.
    if (hasAny([
      'sign in as a worker',
      'sign in as worker',
      'sign into a worker account',
      'log in as a worker',
      'log in as worker',
      'login as a worker',
      'login as worker',
      'log me in as a worker',
      'log me in as worker',
      'sign me in as a worker',
      'worker login',
      'worker sign in',
      'worker account login',
      'ورکر لاگ ان',
      'ورکر کے طور پر لاگ ان',
      'بطور ورکر لاگ ان',
      'ورکر اکاؤنٹ میں لاگ ان',
      'مزدور لاگ ان',
      'worker ke taur par login',
      'mazdoor ke taur par login',
      'worker account mein login',
      'mazdoor login',
      'login as mazdoor',
      'log in as mazdoor',
      'i want to log in as a worker',
      'i want to login as a worker',
      'میں ورکر کے طور پر لاگ ان کرنا چاہتا ہوں',
      'میں ورکر کے طور پر لاگ ان کرنا چاہتی ہوں',
      'میں مزدور کے طور پر لاگ ان کرنا چاہتا ہوں',
      'میں مزدور کے طور پر لاگ ان کرنا چاہتی ہوں',
    ])) {
      return {'intent': 'login_as_worker'};
    }
    if (hasAny([
      'sign in as a customer',
      'sign in as customer',
      'sign into a customer account',
      'log in as a customer',
      'log in as customer',
      'login as a customer',
      'login as customer',
      'log me in as a customer',
      'log me in as customer',
      'sign me in as a customer',
      'customer login',
      'customer sign in',
      'customer account login',
      'کسٹمر لاگ ان',
      'کسٹمر کے طور پر لاگ ان',
      'بطور کسٹمر لاگ ان',
      'گاہک لاگ ان',
      'گاہک کے طور پر لاگ ان',
      'customer ke taur par login',
    ])) {
      return {'intent': 'login_as_customer'};
    }
    if (hasAny([
      'sign in',
      'log in',
      'login',
      'لاگ ان',
      'سائن اِن',
      'سائن ان',
      'لاگ ان کریں',
      'سائن ان کریں',
      'داخل ہوں',
    ])) {
      return {'intent': 'navigate_login'};
    }
    if (hasAny([
      'sign up',
      'signup',
      'register',
      'create an account',
      'create account',
      'رجسٹر',
      'سائن اپ',
      'اکاؤنٹ بنائیں',
      'رجسٹر کریں',
      'رجسٹریشن کریں',
      'اکاؤنٹ کھولیں',
    ])) {
      return {'intent': 'navigate_signup'};
    }

    if (hasAny([
      'go back',
      'back',
      'previous page',
      'واپس جائیں',
      'واپس',
      'پیچھے جائیں',
      'پچھلا صفحہ',
    ])) {
      return {'intent': 'navigate_back'};
    }
    if (hasAny([
      'home',
      'go home',
      'main screen',
      'dashboard',
      'ہوم',
      'گھر',
      'مرکزی صفحہ',
      'ڈیش بورڈ',
    ])) {
      return {'intent': 'navigate_home'};
    }
    if (hasAny([
      'setting',
      'preferences',
      'ترتیبات',
      'سیٹنگز',
      'سیٹنگ',
      'ترتیبات کھولیں',
    ])) {
      return {'intent': 'navigate_settings'};
    }
    if (hasAny(['profile', 'account', 'پروفائل'])) {
      return {'intent': 'navigate_profile'};
    }
    if (hasAny(['privacy', 'پرائیویسی'])) {
      return {'intent': 'view_privacy'};
    }
    if (hasAny(['notification', 'notifications', 'اطلاع', 'نوٹیفکیشن'])) {
      return {'intent': 'view_notifications'};
    }
    if (hasAny(['support', 'customer service', 'help center', 'مدد', 'سپورٹ'])) {
      return {'intent': 'navigate_support'};
    }
    if (hasAny(['chat', 'messages', 'message', 'چیٹ', 'پیغام'])) {
      return {'intent': 'navigate_chat'};
    }
    if (hasAny([
      'price',
      'cost',
      'visit fee',
      'how much',
      'قیمت',
      'کتنے پیسے',
      'فیس',
    ])) {
      return {'intent': 'check_price'};
    }

    if (hasAny(['urdu', 'اردو'])) {
      return {'intent': 'change_language', 'language': 'urdu'};
    }
    if (hasAny(['english', 'انگریزی'])) {
      return {'intent': 'change_language', 'language': 'english'};
    }

    if (hasAny(['earning', 'income', 'kamai', 'آمدنی'])) {
      return {'intent': 'navigate_earnings'};
    }
    if (hasAny(['track', 'tracking', 'visit status', 'location', 'ٹریکنگ'])) {
      return {'intent': 'track_worker'};
    }
    if (hasAny([
      'favorite workers',
      'favourite workers',
      'favorite worker',
      'favourite worker',
      'my favorites',
      'my favourites',
      'favorites',
      'favourites',
      'saved workers',
      'my saved workers',
      'workers i saved',
      'saved worker list',
      'پسندیدہ ورکرز',
      'پسندیدہ ورکر',
      'پسندیدہ کارکن',
      'پسندیدہ مزدور',
      'میرے پسندیدہ ورکر',
      'میرے پسندیدہ کارکن',
      'میری پسندیدہ ورکرز',
      'پسندیدہ دکھائیں',
      'محفوظ ورکرز',
      'pasandeeda workers',
      'pasandeeda worker',
      'mere pasandeeda workers',
      'favourite workers dikhao',
      'favorite workers dikhao',
      'saved workers dikhao',
    ])) {
      return {'intent': 'navigate_favorites'};
    }

    final category = _detectCategory(text);
    if (category != null) {
      return {'intent': 'find_workers', 'category': category};
    }
    if (hasAny([
      'visit',
      'visits',
      'booking',
      'bookings',
      'inspection',
      'معائنہ',
      'معائنے',
      'بکنگ',
      'میرے وزٹ',
      'وزٹ',
      'میرے کام',
      'بکنگ دکھائیں',
      'میری بکنگ',
      'meri booking',
      'mere visits',
      'booking dikhao',
      'visit dikhao',
    ])) {
      return {'intent': 'navigate_bookings'};
    }
    if (hasAny(['find workers', 'show workers', 'nearby worker', 'worker nearby'])) {
      return {'intent': 'find_workers'};
    }

    return _unknown();
  }

  static String? _detectCategory(String text) {
    if (text.contains('plumb') ||
        text.contains('pipe') ||
        text.contains('leak') ||
        text.contains('tap') ||
        text.contains('پلمبر') ||
        text.contains('پلمبنگ') ||
        text.contains('پائپ') ||
        text.contains('نل') ||
        text.contains('لیکج')) {
      return 'plumber';
    }
    if (text.contains('electric') ||
        text.contains('wiring') ||
        text.contains('switch') ||
        text.contains('socket') ||
        text.contains('الیکٹریشن') ||
        text.contains('بجلی') ||
        text.contains('الیکٹرک') ||
        text.contains('تار') ||
        text.contains('سوئچ')) {
      return 'electrician';
    }
    return null;
  }

  static Map<String, dynamic> _unknown() => {
        'intent': 'unknown',
        'message':
            'I could not match that command. Try “open visits”, “find a plumber”, or “open settings”.',
      };
}
