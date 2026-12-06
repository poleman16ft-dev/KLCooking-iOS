import 'package:google_sign_in/google_sign_in.dart';
import 'config.dart';

const driveScope = 'https://www.googleapis.com/auth/drive.file';
const sheetsScope = 'https://www.googleapis.com/auth/spreadsheets.readonly';

abstract class TokenSource {
  bool get available;
  Future<String?> token(List<String> scopes, {required bool interactive});
  Future<void> signOut();
}

class GoogleTokens implements TokenSource {
  bool _init = false;

  @override
  bool get available => kGoogleIosClientId.isNotEmpty;

  Future<void> _ensure() async {
    if (_init) return;
    await GoogleSignIn.instance.initialize(clientId: kGoogleIosClientId);
    _init = true;
  }

  @override
  Future<String?> token(List<String> scopes, {required bool interactive}) async {
    if (!available) return null;
    await _ensure();
    final gs = GoogleSignIn.instance;
    var auth = await gs.authorizationClient.authorizationForScopes(scopes);
    if (auth == null && interactive) {
      try {
        await gs.authenticate(scopeHint: scopes);
      } on GoogleSignInException catch (e) {
        if (e.code == GoogleSignInExceptionCode.canceled) return null;
        rethrow;
      }
      auth = await gs.authorizationClient.authorizationForScopes(scopes) ?? await gs.authorizationClient.authorizeScopes(scopes);
    }
    return auth?.accessToken;
  }

  @override
  Future<void> signOut() async {
    if (!available) return;
    await _ensure();
    await GoogleSignIn.instance.signOut();
  }
}
