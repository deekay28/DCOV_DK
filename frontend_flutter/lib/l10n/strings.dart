import 'package:flutter/widgets.dart';

/// Simple English / Hindi switch. Screens wrap user-facing English text in
/// `context.tr('...')`; when Hindi is selected the text is looked up in
/// [_hi] and falls back to English if it has no translation yet. Using the
/// English sentence itself as the key keeps every screen readable and lets
/// a translation be added without touching widget code.
///
/// The [LangScope] inherited widget sits above the whole app, so changing
/// the language rebuilds every widget that called `context.tr`.

class LangScope extends InheritedWidget {
  final String lang;
  const LangScope({super.key, required this.lang, required super.child});

  static String of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LangScope>()?.lang ?? 'en';

  @override
  bool updateShouldNotify(LangScope old) => old.lang != lang;
}

extension Tr on BuildContext {
  /// [en] translated to the selected language (English if no translation).
  String tr(String en) => LangScope.of(this) == 'hi' ? (_hi[en] ?? en) : en;
  bool get isHindi => LangScope.of(this) == 'hi';
}

/// Translation without a BuildContext (e.g. inside a painter); [lang] 'en'/'hi'.
String trIn(String lang, String en) => lang == 'hi' ? (_hi[en] ?? en) : en;

/// Whether [en] has a Hindi translation (used by tests).
bool hasHindi(String en) => _hi.containsKey(en);

const Map<String, String> _hi = {
  // --- navigation / shell
  'Home': 'होम',
  'Verify': 'जाँच',
  'Catalogue': 'कैटलॉग',
  'History': 'इतिहास',
  'Insights': 'विश्लेषण',
  'Notifications': 'सूचनाएँ',
  'Settings': 'सेटिंग्स',
  'Sign in': 'साइन इन',
  'Online': 'ऑनलाइन',
  'Offline': 'ऑफ़लाइन',
  'Origin verification': 'उत्पत्ति सत्यापन',
  'Drone Component Origin Verification': 'ड्रोन पुर्ज़ा उत्पत्ति सत्यापन',

  // --- home
  'Good morning': 'सुप्रभात',
  'Good afternoon': 'नमस्कार',
  'Good evening': 'शुभ संध्या',
  'Start a check': 'जाँच शुरू करें',
  'Scan code': 'कोड स्कैन करें',
  'Barcode or QR label': 'बारकोड या QR लेबल',
  'Photograph': 'फ़ोटो लें',
  'Chip or whole PCB': 'चिप या पूरा PCB',
  'Type marking': 'मार्किंग टाइप करें',
  'As etched on the part': 'जैसा पुर्ज़े पर लिखा है',
  'Check a whole drone': 'पूरे ड्रोन की जाँच',
  'Upload the parts list (BOM) and get a PASS / REVIEW / FAIL scorecard':
      'पुर्ज़ों की सूची (BOM) डालें और PASS / REVIEW / FAIL स्कोरकार्ड पाएँ',
  'Tools': 'उपकरण',
  'Drone BOM': 'ड्रोन BOM',
  'Inspections': 'निरीक्षण',
  'Reports': 'रिपोर्ट',
  'Analytics': 'विश्लेषिकी',
  'Alerts': 'अलर्ट',
  'About & limits': 'परिचय और सीमाएँ',
  'Present': 'प्रस्तुति',
  'Presenting': 'प्रस्तुति चालू',
  'Presentation mode': 'प्रस्तुति मोड',
  'Bundled database': 'अंतर्निहित डेटाबेस',
  'Imported database': 'आयातित डेटाबेस',
  'Synced database': 'सिंक डेटाबेस',
  'to sync': 'सिंक बाकी',
  'Catalogue at a glance': 'कैटलॉग एक नज़र में',
  'records': 'रिकॉर्ड',
  'Chinese origin': 'चीनी मूल',
  'Non-Chinese': 'गैर-चीनी',
  'Origin unknown': 'मूल अज्ञात',
  'Chinese-origin parts sit in CRITICAL subsystems': 'चीनी मूल के पुर्ज़े CRITICAL उप-प्रणालियों में हैं',
  'Recent checks': 'हाल की जाँचें',
  'See all': 'सभी देखें',
  'checked on this device': 'इस डिवाइस पर जाँचे गए',
  'Chinese origin found': 'चीनी मूल पाया गया',
  'No checks yet. Scan or type a marking to start.': 'अभी कोई जाँच नहीं। शुरू करने के लिए मार्किंग स्कैन या टाइप करें।',
  'No catalogue match': 'कैटलॉग में नहीं मिला',
  'Screening support only — a green result is not a clearance.':
      'केवल स्क्रीनिंग सहायता — हरा परिणाम मंज़ूरी नहीं है।',

  // --- verify
  'Check a component': 'पुर्ज़े की जाँच करें',
  'Type the marking as etched, or scan / photograph it. Case, spaces and dashes are ignored.':
      'मार्किंग जैसी लिखी है वैसी टाइप करें, या स्कैन / फ़ोटो लें। बड़े-छोटे अक्षर, स्पेस और डैश अनदेखे होते हैं।',
  'VERIFY': 'जाँचें',
  'Other lines on the package (optional)': 'पैकेज पर अन्य पंक्तियाँ (वैकल्पिक)',
  'Used to detect re-marked chips: country and site codes are cross-checked.':
      'दोबारा मार्क की गई चिप पकड़ने के लिए: देश और साइट कोड मिलाए जाते हैं।',
  'SCAN CODE': 'कोड स्कैन',
  'PHOTOGRAPH CHIP': 'चिप की फ़ोटो',
  'Barcode / QR label': 'बारकोड / QR लेबल',
  'Read markings (OCR)': 'मार्किंग पढ़ें (OCR)',
  'DEMO MARKINGS — TAP TO TRY': 'डेमो मार्किंग — आज़माने के लिए टैप करें',
  'VERDICT': 'निर्णय',
  'PDF REPORT': 'PDF रिपोर्ट',
  'EVIDENCE': 'साक्ष्य',
  'CATALOGUE RECORD': 'कैटलॉग रिकॉर्ड',

  // --- verdict headlines (catalogue)
  'CHINESE COMPONENT DETECTED': 'चीनी पुर्ज़ा पाया गया',
  'NON-CHINESE COMPONENT': 'गैर-चीनी पुर्ज़ा',
  'COMPONENT NOT FOUND': 'पुर्ज़ा नहीं मिला',
  'ORIGIN UNKNOWN': 'मूल अज्ञात',
  'ORIGIN NOT CONFIRMED': 'मूल पुष्ट नहीं',
  'CHINESE ORIGIN MARKED ON PACKAGE': 'पैकेज पर चीनी मूल अंकित',
  'MARKING INCONSISTENT': 'मार्किंग असंगत',
  'IDENTITY UNCERTAIN - REQUIRES MANUAL REVIEW': 'पहचान अनिश्चित - मैनुअल समीक्षा आवश्यक',
  'PROBABLE CHINESE COMPONENT - CONFIRM MARKING': 'संभावित चीनी पुर्ज़ा - मार्किंग पुष्ट करें',
  'OEM NON-CHINESE - COMPONENT ORIGIN NOT DOCUMENTED': 'निर्माता गैर-चीनी - पुर्ज़े का मूल दर्ज नहीं',
  'CHINESE MANUFACTURER - COMPONENT ORIGIN PRESUMED CHINESE': 'चीनी निर्माता - पुर्ज़ा चीनी मूल का माना गया',
  'NOT IN CATALOGUE - REQUIRES MANUAL REVIEW': 'कैटलॉग में नहीं - मैनुअल समीक्षा आवश्यक',
  // verdict explanations
  'Do not fit. Record the finding against the inspection.': 'न लगाएँ। निरीक्षण में यह निष्कर्ष दर्ज करें।',
  'No Chinese-origin record matched this marking. This is not a clearance.':
      'इस मार्किंग से कोई चीनी-मूल रिकॉर्ड नहीं मिला। यह मंज़ूरी नहीं है।',
  'The part is in the catalogue but its origin was never established.':
      'पुर्ज़ा कैटलॉग में है पर उसका मूल कभी तय नहीं हुआ।',
  'Nothing in the catalogue matches this marking.': 'कैटलॉग में इस मार्किंग से कुछ मेल नहीं खाता।',
  'The match is too weak to rely on the recorded origin.': 'मेल इतना कमज़ोर है कि दर्ज मूल पर भरोसा नहीं किया जा सकता।',

  // --- online lookup
  'ORIGIN LOOKUP (FREE)': 'मूल खोज (मुफ़्त)',
  'SEARCH ONLINE': 'ऑनलाइन खोजें',
  'SEARCH AGAIN': 'फिर खोजें',
  'SEARCH IN BROWSER': 'ब्राउज़र में खोजें',
  'SEARCH ON GOOGLE': 'Google पर खोजें',
  'CHINESE ORIGIN COMPONENT FOUND': 'चीनी मूल का पुर्ज़ा मिला',
  'POSSIBLE CHINESE ORIGIN COMPONENT - CONFIRM': 'संभावित चीनी मूल का पुर्ज़ा - पुष्टि करें',
  'NO CHINESE LINK FOUND - NOT A CLEARANCE': 'कोई चीनी संबंध नहीं मिला - मंज़ूरी नहीं',

  // --- BOM
  'Drone BOM check': 'ड्रोन BOM जाँच',
  'Check every part of a drone at once': 'ड्रोन के सभी पुर्ज़े एक साथ जाँचें',
  'Choose the drone\'s parts list (Excel, CSV or text). Each line is checked against the offline catalogue; nothing leaves the phone.':
      'ड्रोन के पुर्ज़ों की सूची चुनें (Excel, CSV या टेक्स्ट)। हर पंक्ति ऑफ़लाइन कैटलॉग से जाँची जाती है; कुछ भी फ़ोन से बाहर नहीं जाता।',
  'CHOOSE FILE': 'फ़ाइल चुनें',
  'PASTE LIST': 'सूची चिपकाएँ',
  'TRY SAMPLE DRONE': 'नमूना ड्रोन आज़माएँ',
  'Paste the parts list': 'पुर्ज़ों की सूची चिपकाएँ',
  'One part number per line, or a table copied from Excel.': 'हर पंक्ति में एक पार्ट नंबर, या Excel से कॉपी की गई तालिका।',
  'CHECK': 'जाँचें',
  'Compliance scorecard': 'अनुपालन स्कोरकार्ड',
  'RATING': 'रेटिंग',
  'Parts': 'पुर्ज़े',
  'Chinese': 'चीनी',
  'In CRITICAL': 'CRITICAL में',
  'Unknown': 'अज्ञात',
  'Not found': 'नहीं मिला',
  'verified non-Chinese': 'गैर-चीनी सत्यापित',
  'All': 'सभी',
  'CHECK UNKNOWN PARTS ONLINE': 'अज्ञात पुर्ज़े ऑनलाइन जाँचें',
  'NEW LIST': 'नई सूची',
  'Parts, worst first': 'पुर्ज़े, सबसे गंभीर पहले',

  // --- PDF dialog
  'PDF report details': 'PDF रिपोर्ट विवरण',
  'Unit / organisation': 'यूनिट / संगठन',
  'Inspected by (name / rank)': 'निरीक्षक (नाम / रैंक)',
  'Drone / item ID': 'ड्रोन / आइटम ID',
  'Remarks (optional)': 'टिप्पणी (वैकल्पिक)',
  'CANCEL': 'रद्द करें',
  'CREATE PDF': 'PDF बनाएँ',
  'EXPORT PDF': 'PDF निर्यात',

  // --- settings
  'APPEARANCE': 'रूप-रंग',
  'Theme': 'थीम',
  'Language': 'भाषा',
  'App icon': 'ऐप आइकन',
  'Main icon': 'मुख्य आइकन',
  'Second icon': 'दूसरा आइकन',
  'SECURITY': 'सुरक्षा',
  'Unlock with fingerprint / face': 'फ़िंगरप्रिंट / चेहरे से अनलॉक',
  'Show app tour again': 'ऐप टूर फिर दिखाएँ',

  // --- tour
  'Welcome to Trishakti Kavach': 'त्रिशक्ति कवच में आपका स्वागत है',
  'Finds Chinese-origin parts in drones, fully offline. Three powers protect every check: the catalogue, the marking analysis and the online origin search.':
      'ड्रोन में चीनी मूल के पुर्ज़े पूरी तरह ऑफ़लाइन पकड़ता है। तीन शक्तियाँ हर जाँच की रक्षा करती हैं: कैटलॉग, मार्किंग विश्लेषण और ऑनलाइन मूल खोज।',
  'Check any part in seconds': 'किसी भी पुर्ज़े की जाँच सेकंडों में',
  'Scan its label, photograph the chip, or type the marking. Red means Chinese origin, green means no Chinese record, amber means origin unknown.':
      'लेबल स्कैन करें, चिप की फ़ोटो लें, या मार्किंग टाइप करें। लाल = चीनी मूल, हरा = कोई चीनी रिकॉर्ड नहीं, पीला = मूल अज्ञात।',
  'Load the drone\'s parts list to check every component at once and get a PASS / REVIEW / FAIL scorecard.':
      'ड्रोन के पुर्ज़ों की सूची डालें, सभी पुर्ज़े एक साथ जाँचें और PASS / REVIEW / FAIL स्कोरकार्ड पाएँ।',
  'Reports you can sign': 'हस्ताक्षर योग्य रिपोर्ट',
  'Create a PDF of any check, a drone scorecard or the history, and share it on WhatsApp, email or print it.':
      'किसी भी जाँच, ड्रोन स्कोरकार्ड या इतिहास की PDF बनाएँ, और WhatsApp, ईमेल से भेजें या प्रिंट करें।',
  'SKIP': 'छोड़ें',
  'NEXT': 'आगे',
  'START': 'शुरू करें',
  // --- settings / lock (2)
  'SETTINGS': 'सेटिंग्स',
  'CONNECTION': 'कनेक्शन',
  'SCREEN LOCK': 'स्क्रीन लॉक',
  'DEVICE': 'डिवाइस',
  'SESSION': 'सत्र',
  'Uses the phone\'s own sensor. The PIN still works.': 'फ़ोन का अपना सेंसर इस्तेमाल होता है। PIN भी काम करता रहेगा।',
  'Session locked': 'सत्र लॉक है',
  'Enter your screen-lock PIN to continue.': 'जारी रखने के लिए स्क्रीन-लॉक PIN डालें।',
  'UNLOCK': 'अनलॉक',
  'USE FINGERPRINT / FACE': 'फ़िंगरप्रिंट / चेहरा इस्तेमाल करें',
  'ALL': 'सभी',
  'CHINESE': 'चीनी',
  'NON-CHINESE': 'गैर-चीनी',
  'All subsystems': 'सभी सबसिस्टम',
  'CATALOGUE': 'कैटलॉग',
  'HISTORY': 'इतिहास',
  'ANALYTICS': 'विश्लेषण',
  'INSPECTIONS': 'निरीक्षण',
  'REPORTS': 'रिपोर्ट',
  'Take a photo': 'फ़ोटो लें',
  'Choose from gallery': 'गैलरी से चुनें',
  'A photo already on this phone': 'इस फ़ोन में पहले से मौजूद फ़ोटो',
  'Photograph chip': 'चिप की फ़ोटो',
  'Photograph part': 'पुर्ज़े की फ़ोटो',
  'Motor, GPS, remote, gimbal...': 'मोटर, GPS, रिमोट, जिम्बल...',
  'Parts guide': 'पुर्ज़ा गाइड',
  'Drone parts guide': 'ड्रोन पुर्ज़ा गाइड',
  'PHOTOGRAPH WHOLE PART': 'पूरे पुर्ज़े की फ़ोटो',
  'Motor, GPS, flight controller, remote, gimbal, propeller...': 'मोटर, GPS, फ़्लाइट कंट्रोलर, रिमोट, जिम्बल, प्रोपेलर...',
  'Component photo check': 'पुर्ज़ा फ़ोटो जाँच',
  '1. What is this part?': '1. यह कौन-सा पुर्ज़ा है?',
  'Part type': 'पुर्ज़े का प्रकार',
  'Recognised from the label': 'लेबल से पहचाना गया',
  'Text on the part (brand, model, labels)': 'पुर्ज़े पर लिखा (ब्रांड, मॉडल, लेबल)',
  'CHECK AGAIN': 'फिर जाँचें',
  'Check again': 'फिर जाँचें',
  '2. What the label shows': '2. लेबल क्या बताता है',
  'Nothing on the label points to a maker or a country.': 'लेबल पर निर्माता या देश का कोई संकेत नहीं है।',
  '3. Search online': '3. ऑनलाइन खोजें',
  'SEARCH THE WEB': 'वेब पर खोजें',
  'GOOGLE IMAGES': 'गूगल इमेज',
  'DUCKDUCKGO IMAGES': 'डकडकगो इमेज',
  'Text search sends only the words above (no photo) to DuckDuckGo.': 'टेक्स्ट खोज केवल ऊपर लिखे शब्द (फ़ोटो नहीं) DuckDuckGo को भेजती है।',
  '4. Image search with the photo': '4. फ़ोटो से इमेज खोज',
  'SEND PHOTO TO GOOGLE LENS': 'फ़ोटो गूगल लेंस को भेजें',
  'What did the image search show?': 'इमेज खोज में क्या दिखा?',
  'Listed as Chinese': 'चीनी के रूप में सूचीबद्ध',
  'Listed as non-Chinese': 'गैर-चीनी के रूप में सूचीबद्ध',
  'Could not tell': 'पता नहीं चला',
  'Brand or listing seen (optional)': 'दिखा ब्रांड या लिस्टिंग (वैकल्पिक)',
  '5. Know this part': '5. इस पुर्ज़े को जानें',
  'SAVE TO HISTORY': 'इतिहास में सहेजें',
  'SAVED': 'सहेजा गया',
  'Saved to History.': 'इतिहास में सहेजा गया।',
  'Saved to History and the active inspection.': 'इतिहास और सक्रिय निरीक्षण में सहेजा गया।',
  'The photo will leave this phone': 'फ़ोटो इस फ़ोन से बाहर जाएगी',
  'CONTINUE': 'जारी रखें',
  'Where': 'कहाँ',
  'China risk': 'चीन जोखिम',
  'What to look for': 'क्या देखें',
  'Known makers (compare look-alikes)': 'ज्ञात निर्माता (मिलते-जुलते से तुलना करें)',
  'CHECK A PART BY PHOTO': 'फ़ोटो से पुर्ज़ा जाँचें',
  'All parts': 'सभी पुर्ज़े',
  'FPV / strike drone': 'FPV / स्ट्राइक ड्रोन',
  'Surveillance multirotor': 'निगरानी मल्टीरोटर',
  'Logistics / heavy-lift drone': 'लॉजिस्टिक्स / भारी-भार ड्रोन',
  'Fixed-wing / VTOL drone': 'फ़िक्स्ड-विंग / VTOL ड्रोन',
  'Chinese company': 'चीनी कंपनी',
  'Made in China': 'चीन में निर्मित',
  'Non-Chinese brand': 'गैर-चीनी ब्रांड',
  'results': 'परिणाम',
  'Chinese makers in the results': 'परिणामों में चीनी निर्माता',
  'Other makers in the results': 'परिणामों में अन्य निर्माता',
  'DOUBTFUL - CHINESE LINK, CHECK THOROUGHLY': 'संदिग्ध - चीनी संबंध, गहन जाँच करें',
  'DOUBTFUL - NOT IDENTIFIED, CHECK THOROUGHLY': 'संदिग्ध - पहचान नहीं हुई, गहन जाँच करें',
  'Photograph a drone part': 'ड्रोन पुर्ज़े की फ़ोटो लें',
  'Photograph a chip or PCB': 'चिप या PCB की फ़ोटो लें',
};
