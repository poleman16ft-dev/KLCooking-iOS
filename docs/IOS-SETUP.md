# KL Cooking iOS: Google sign-in setup (optional)

Without this the app works offline. With it you get Drive backup/sync (shared with the Android app) and private Google Sheets import.

1. Go to <https://console.cloud.google.com/> and create (or reuse) a project.
2. APIs & Services, Library: turn on **Google Drive API** and **Google Sheets API**.
3. APIs & Services, OAuth consent screen: set it up (External), add yourself as a test user. Add scopes `drive.file` and `spreadsheets.readonly`.
4. APIs & Services, Credentials, Create credentials, **OAuth client ID**, application type **iOS**, bundle ID `com.klventures.klcooking`. Copy the **Client ID** (looks like `123456-abc.apps.googleusercontent.com`).
5. In Codemagic, open the app, Environment variables, add `GOOGLE_IOS_CLIENT_ID` = that client ID. Run the build again. The build fills in the sign-in URL scheme and the client ID automatically (`codemagic.yaml`).
6. In the app: Settings, Connect Google Drive.

Sharing links also need the web address and API key (Settings, Sharing), same as Android.
