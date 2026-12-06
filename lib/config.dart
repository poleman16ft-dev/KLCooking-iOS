/// Google sign-in for Drive sync and private Sheets.
/// Create an "iOS" OAuth client in Google Cloud (bundle id com.klventures.klcooking) and paste its client id here.
/// The same id (and its reversed form) must be in ios/Runner/Info.plist; see docs/IOS-SETUP.md.
/// Leave empty and the app still works fully offline, with link/text/public-sheet import and cookbook files.
const String kGoogleIosClientId = String.fromEnvironment('GOOGLE_IOS_CLIENT_ID', defaultValue: '');

const String kAppVersion = '1.10.0';
const String kAppBuild = '1';
