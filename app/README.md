<p align="center">
  <img src="../web/static/svgs/logo_text_two_line_dark.svg" alt="hiiko" height="140">
</p>

# hiiko — aplicația mobilă

Aplicația mobilă Flutter (iOS și Android) pentru **hiiko**: catalog de trasee, hărți offline pe masive, înregistrare GPS, planificare de rute, navigație pas cu pas și funcții de siguranță (SOS).

## Cerințe

| Componentă | Versiune |
| --- | --- |
| Flutter | 3.47+ (canal `stable`, CI folosește `3.47.8`) |
| Dart | `^3.13.0` |
| Android | `minSdk` 26 (Android 8.0), `compileSdk` 37, JDK 17 |
| iOS | 15.0+, Xcode |
| Backend hiiko | compatibil cu `kMinimumServerVersion` din [`lib/util/server_compatibility.dart`](lib/util/server_compatibility.dart) |

## Rulare locală

```bash
cd app
flutter doctor
flutter pub get
flutter run
```

Aplicația se conectează la serverul SvelteKit (port `5173` pentru `npm run dev`, `3000` pentru build-ul de producție — nu direct la PocketBase pe `8090`). Pe simulatorul iOS poți folosi `http://127.0.0.1:5173`; pe Android folosește `adb reverse tcp:5173 tcp:5173` înainte de lansare. Asigură-te că `ORIGIN` pe server corespunde exact cu URL-ul introdus în aplicație.

## Generare cod și localizare

- Modele `freezed` / `json_serializable`, provideri Riverpod și entități ObjectBox:
  ```bash
  dart run build_runner build --delete-conflicting-outputs
  ```
  Păstrează [`lib/objectbox-model.json`](lib/objectbox-model.json) și `lib/objectbox.g.dart` sincronizate (nu regenera `objectbox-model.json` de la zero).
- Localizări (`lib/i18n/app_*.arb`, șablon `app_en.arb`):
  ```bash
  flutter gen-l10n
  ```

## Teste și verificări

```bash
cd app
flutter analyze --no-fatal-infos
flutter test
```

Testul [`test/util/gpx/corpus_test.dart`](test/util/gpx/corpus_test.dart) citește [`../fixtures/gpx-corpus`](../fixtures/gpx-corpus) pentru a garanta paritatea distanțelor și a diferențelor de nivel cu implementarea TypeScript din `web/`.

## Note platformă

- **Bundle / Application ID:** `ro.hiiko.app`
- **Schema URL OAuth:** `hiiko://`
- **iOS:** deschide `ios/Runner.xcworkspace`; **nu** rula `pod install` fără aprobare (`ios/Podfile.lock` trebuie să rămână nemodificat). Configurarea manuală pentru Share Extension (`ro.hiiko.app.ShareExtension`, App Group `group.ro.hiiko.app`) este documentată în [`ios/SHARE_EXTENSION_SETUP.md`](ios/SHARE_EXTENSION_SETUP.md).
- **Android:** semnarea de release folosește `android/key.properties` (necomitat în git).

## Licență și atribuire

hiiko este bazat pe [wanderer](https://github.com/open-wanderer/wanderer) (Flomp), AGPL-3.0. Vezi [`../LICENSE`](../LICENSE) pentru textul complet al licenței.
