# ZENBA — Guia per a agents

## Projecte
- App Flutter (material 3, tema fosc) multijugador de preguntes amb Firebase.
- Bundle/paquet: `com.example.zenba`. Projecte Firebase: `zenba-3a261` (`firebase.json`, `lib/firebase_options.dart`).
- Backend: Cloud Firestore (`games`, historial) i Firebase Auth. Preferències locals amb `shared_preferences`.
- Idiomes suportats: `en`, `es`, `fr`, `de`, `it`, `pt`, `ca`, `zh` (`lib/Utils/translations.dart`). Idioma per defecte detectat del dispositiu (`en` com a fallback).
- Estructura:
  - `lib/main.dart`: entrada i menú principal.
  - `lib/screens/`: `create_game_screen`, `join_game_screen`, `lobby_screen`, `game_screen`, `history_screen`.
  - `lib/services/firestore_service.dart`: accés a Firestore.
  - `lib/questions_data.dart`: banc de preguntes.
  - `lib/firebase_options.dart`: configuració Firebase generada (no editar a mà).

## Entorn
- Flutter 3.38.5 / Dart 3.10.4 a `C:\flutter`. Android SDK a `C:\Users\XESC-Laptop\AppData\Local\Android\Sdk` (JDK 21 via Flutter config).
- Firebase CLI 16.0.0 instal·lat globalment (`firebase`). Autenticat com `cesc.miralles.alsina@gmail.com` amb el projecte actiu `zenba-3a261`.
- Chrome no està instal·lat; per web servir `flutter run -d edge`.
- AVDs disponibles: `Pixel_3a_API_34` i `ASLTV_TEST`.
- No hi ha tests a `test/`; `flutter analyze` és la comprovació bàsica (hi ha avisos/infos preexistents).

## MCP disponibles (OpenCode)
- `dart`: `dart mcp-server` — preferir eines MCP (`dart analyze_files`, `dart pub`, tests, hot reload) abans que la shell per a Dart/Flutter.
- `firebase`: `firebase mcp` — consultar projecte/apps/SDK config, desplegaments, etc. Actiu amb el projecte `zenba-3a261`.
- `android-studio`: MCP remot a `http://127.0.0.1:64342/stream`; només connecta amb Android Studio obert (servidor MCP activat a Settings).
- `vsdbg`: depurador de Visual Studio (ja connectat).

## Ordres útils
```powershell
flutter pub get
flutter analyze
flutter run -d edge
flutter emulators --launch Pixel_3a_API_34
flutter build apk --release
dart format lib
```
