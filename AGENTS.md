# EventVOX-Webkiosk: instructies voor agents

Kiosk-browser voor Zebra TC51-PDA's (Android 6–8.1) die één website fullscreen toont, in de praktijk de
EventVOX-scanterminal (`https://eventvox.nl/scanterminal?serial={serial}`, repository Voxxie/eventvox-frontend,
`public/scanterminal/`). De app is als *device owner* ingericht (lock task, eigen startscherm), zit in de weg van niemand
die geen kiosk-app gebruikt, en voegt toe wat een WebView mist: NFC, batterij, trillen, wifi, scanner (DataWedge),
updates, beheer op het toestel. Teksten voor gebruikers en commentaar in de code zijn **Nederlands**.

## Harde regels (nooit breken)

Elke geïnstalleerde versie, hoe oud ook, moet **rechtstreeks naar de nieuwste** kunnen updaten, en dat moet altijd zo
blijven. Een toestel op v0.0.1 haalt `update.json`, ziet een hoger `versionCode` en installeert meteen de nieuwste APK,
zonder tussenversies. Daarom:

1. **Pakketnaam blijft `nl.webkiosk`.** Een andere naam is voor Android een andere app: geen update, en de device owner
   is weg (alleen een fabrieksreset helpt dan).
2. **Altijd dezelfde keystore** (secret `KEYSTORE_BASE64`, alias `webkiosk`, wachtwoord in `KEYSTORE_PASSWORD`; het
   origineel bewaart de eigenaar buiten git). Een andere sleutel = Android weigert de update. Nooit een nieuwe sleutel
   laten maken in CI (`REQUIRE_KEYSTORE=1`).
3. **`update.json` blijft op dezelfde plek en in hetzelfde formaat**:
   - stabiel: `https://github.com/Voxxie/eventvox-kioskapp/releases/latest/download/update.json`
   - test: `https://github.com/Voxxie/eventvox-kioskapp/releases/download/beta/update.json`
   - formaat: `{ versionCode, versionName, url, sha256, notes }`; velden mogen erbij, nooit eruit of hernoemd. Oude
     versies lezen alleen deze vijf (`Updater.fetch`).
   - De repository blijft **openbaar**: de toestellen downloaden zonder inloggen.
4. **`versionCode` stijgt altijd.** Tag `vMAJOR.MINOR.PATCH` (MINOR en PATCH 0–99) → `MAJOR*10000 + MINOR*100 + PATCH`.
   Nooit een tag hergebruiken of verlagen. Lokale builds zijn `0.0.0-dev` (versionCode 0).
5. **Geen tussenstappen nodig.** Een nieuwe versie moet werken met de opgeslagen instellingen (`SharedPreferences`
   "kiosk") van **elke** oudere versie: ontbrekende sleutels krijgen een standaardwaarde, oude sleutels blijven geldig.
   Nooit een "migratie" die aanneemt dat een bepaalde tussenversie al gedraaid heeft.
6. **Android 8.1 blijft ondersteund** (`minSdkVersion` ≤ 21, TC51 heeft Android 6/7/8.1). Verhoog `targetSdkVersion`
   alleen als stille installatie (PackageInstaller als device owner), `file://`-installatie zonder device owner en de
   toestemmingen getest zijn; tot nu toe 23.
7. **De JavaScript-koppeling is een contract** met eventvox-frontend (zie hieronder): methoden, events en
   veldnamen alleen toevoegen, nooit verwijderen of hernoemen. Websites zonder de app mogen niets merken.
8. **Geen geheimen in logboek, status of git**: geen wachtwoorden, wifi-sleutels, tokens of PIN in `KioskLog`,
   `getStatus()`, `update.json` of commits. De keystore en `webkiosk.keystore` staan in `.gitignore`.

## Bouwen en releasen

De hulpklassen (`NetworkScreen`, `AdminScreen`, `FindMe`) krijgen de Activity mee (`a`) en gebruiken de velden van
`MainActivity` (package-private); `Battery` en `Scripts` zijn statisch.

- **Geen Gradle, geen Android Studio.** `build.sh` gebruikt Debian-pakketten:
  `apt install aapt apksigner zipalign android-sdk-platform-23 dalvik-exchange default-jdk`, dan `./build.sh`
  (APK: `webkiosk.apk`; variabelen `VERSION_NAME`, `VERSION_CODE`, `KEYSTORE`, `KEYSTORE_PASSWORD`, `KEY_ALIAS`,
  `OUTPUT`, `REQUIRE_KEYSTORE`).
- **Java 8-syntaxis, geen lambdas of method references**: `dalvik-exchange` (dx) kent geen invokedynamic. Gebruik
  anonieme klassen (`new Runnable() { ... }`). Gecompileerd tegen `android-23/android.jar`.
- **Nieuwere Android-API's**: aanroepen via reflectie of `Build.VERSION.SDK_INT`-controle. Moet een klasse uit een
  nieuwere API in een methodesignatuur staan (zoals `RenderProcessGoneDetail` voor `onRenderProcessGone`), zet dan een
  stub in `app/stubs/`: die staat alleen op het classpath, niet in de APK. Zo'n override krijgt **geen** `@Override`.
- **Release maken** (één klik): Actions > *Release maken* (`new-release.yml`, alleen op `main`): eerst de proef op
  Android (`android-test.yml` via `workflow_call`; rood = geen release, `zonder_proef` alleen in nood), dan volgend versienummer
  (patch/minor/major, MINOR en PATCH tot 99), notities van GitHub (de gemergde PR's) of eigen tekst, de release (gewoon of
  pre-release, eerst als **concept**) en dan `release.yml` via `workflow_call` (een release van GITHUB_TOKEN start die niet
  vanzelf); die publiceert het concept pas als `webkiosk.apk` en `update.json` eraan hangen, zodat
  `releases/latest/download/update.json` nooit een 404 geeft.
- **Release** = GitHub-release met tag `vX.Y.Z` → `.github/workflows/release.yml` bouwt, ondertekent, hangt
  `webkiosk-<versie>.apk`, `webkiosk.apk`, `.sha256`, `update.json` en een zip (APK + scripts + config) aan de release,
  en werkt de rollende pre-release **`beta`** bij (het testkanaal; geen versie, niet installeren).
- **Testkanaal**: markeer een release eerst als *pre-release*; alleen toestellen met `update_channel=beta` krijgen hem.
  Werkt hij, dan een gewone release (of het vinkje weghalen).
- `webkiosk.apk` en `*.zip` staan niet in git; de releases zijn de enige bron.

## Opbouw

| Bestand | Wat |
|---|---|
| `app/src/nl/webkiosk/MainActivity.java` | De Activity: WebView (`createWeb()`), kiosk/device owner, NFC (reader mode), DataWedge, toetsenbord-focus en wifi-QR via toetsen, wifi, trillen, updates, crash-herstel, terminal-identiteit, nachtelijk herladen, volume, dimmen, status/diagnose. Secties met `// ---------- naam ----------`. |
| `NetworkScreen.java` | Offline-balk en het netwerkscherm (`WifiBridge`, `assets/wifi.*`). |
| `AdminScreen.java` | Beheerscherm (`AdminBridge`, `adminState()`, `applySetting()`, `adminAction()`) en beheer-QR-codes. |
| `FindMe.java` | Zoek mij en de locatie daarbij. |
| `Battery.java` / `Scripts.java` | Accu als JSON (met Zebra-accu); de JavaScript die de app in de pagina zet (batterij, trillen). |
| `AdminReceiver.java` | Device admin; na inrichten met een QR-code (frontend admin-tenant, `provisionQrText`) de admin extras bewaren, toegepast door `applyProvisionExtras()`. Het handtekening-checksum in die QR-code is de SHA-256 van het certificaat: nog een reden om de keystore nooit te wisselen. |
| `Updater.java` / `UpdateReceiver.java` | `update.json` ophalen (redirects zelf volgen), APK downloaden + SHA-256, stil installeren (device owner) of via Android; herstart na `MY_PACKAGE_REPLACED`. |
| `WifiProfiles.java` | Wifi uit `webkiosk.properties`, wifi-QR-codes (`parseQr`), toevoegen/verbinden, netwerken in de buurt. |
| `DataWedge.java` | Eigen DataWedge-profiel "EventVOX-Webkiosk" (scanner aan, toetsaanslagen uit, scan als intent `nl.webkiosk.SCAN`). |
| `TokenVault.java` | Geheim versleuteld in de Android Keystore (AES-GCM): het terminal-token van de scanterminal. |
| `Mobile.java` / `MobileType.java` | Mobiel internet (modem, 4G/5G): `json()` voor `getNetwork()`/`getStatus()`, `PhoneStateListener` voor signaal en (Android 11+) 5G NSA (stub `TelephonyDisplayInfo`), event `webkiosk-network`; `MobileType.name()` zonder Android (getest in `tests/MobileTypeTest.java`). |
| `KioskLog.java` | Logboek op het toestel (laatste 300 regels) voor diagnose; het bestand groeit tot 350 regels en wordt dan in één keer ingekort (bijna elke regel is een toevoeging). |
| `Policies.java` | Regels zonder Android, getest in `tests/PoliciesTest.java`: `installWaitReason()` (wanneer een update mag installeren), `recentTimes()`/`crashText()` (crash van de app). Nieuwe logica die zonder Android kan: hier of in een eigen klasse, met een test. |
| `app/assets/admin.*` | Beheerscherm (HTML, opent na 10× tikken op dezelfde plek + PIN of een beheer-QR-code). Een overzicht (statustegels, snelle acties, menu) en detailschermen (`.view[data-view]`, `go()`); zeldzame opties onder *Meer opties*; instellingen uit EventVOX krijgen *via EventVOX* (`remoteKeys`). Praat via `window.Kiosk`. |
| `app/assets/wifi.*` | Scherm "Netwerk toevoegen" (offline): wifi-QR-code of netwerk in de buurt. Praat via `window.WifiQr`. |
| `app/stubs/` | Alleen om te compileren (zie boven). |
| `webkiosk.properties` | Voorbeeldconfiguratie; wordt op `/sdcard/webkiosk.properties` gezet door `provision.*`. |
| `provision.sh` / `.bat` | Richt alle via USB (adb) aangesloten toestellen in: installeren, config, device owner, starten. |

De HTML-schermen in `assets/` draaien in een WebView op Android 8: **geen** CSS `gap` in flexbox, `inset`, optional
chaining (`?.`) of `??` in `assets/*.js`; ES5/vroege ES2015 en `closest()` zijn goed.

## Configuratie

Prioriteit: `webkiosk.properties` (alleen een **gewijzigd** bestand wordt opnieuw toegepast, stempel `cfg_stamp`) →
intent-extras (`url`, `pin`) → wat in het beheerscherm is ingesteld (opgeslagen in `SharedPreferences` "kiosk").
Sleutels: `url` (met `{serial}`, `{version}`, `{model}`), `pin`, `menu_taps`, `keep_screen_on`, `reload_minutes`,
`ignore_ssl_errors`, `nfc_mode`, `nfc_uid_format`, `nfc_keyboard_value`, `nfc_send_enter`, `nfc_debounce_ms`,
`nfc_refresh_seconds`, `volume_lock`, `dim_minutes`, `dim_level`, `nightly_reload`, `nightly_hour`, `low_battery`,
`orientation`, `update_channel`, `nfc_sound`, `nfc_read_ndef`,
`auto_update`, `update_mobile`, `update_check_hours`, `update_url`, `wifi.N.ssid|password|security|hidden|priority`,
`wifi_remove_others`, `wifi_lockdown`, `wifi_qr`, `datawedge`, `scan_mode`, `vibrate`.
Een nieuwe sleutel: standaardwaarde in de code, inlezen in `readFileConfig()`, tonen/wijzigen in `adminState()` en
`applySetting()` (`AdminScreen`) (lijsten `STRING_KEYS`/`BOOL_KEYS`/`INT_KEYS`), in `webkiosk.properties` en in de README.

## Contract met EventVOX (eventvox-frontend, eventvox-backend)

**User agent**: de app zet `EventVOX-Webkiosk/<versie>` achter de user agent; de backend bewaart die per terminal en
de frontend toont "Kiosk-app" (`kioskAppText`).

**`window.WebKiosk`** (in de website):

| Methode | Geeft |
|---|---|
| `nfcAvailable()`, `nfcEnabled()` | boolean |
| `getBattery()` | JSON `{ present, level, charging, full, plugged, health, temperature, voltage, technology, pack?, raw }`; `present` false: geen accu (Zebra CC600/CC6000, `Battery.noBatteryModel()`), dan alleen `{ present, level 100, charging, full, plugged }` en `navigator.getBattery()` zoals een toestel zonder accu (`chargingTime` 0); `pack` = Zebra-accu `{ percent, cycles, decommission, serial, part_number, manufactured, rated_capacity }` |
| `getWifi()` | JSON `{ connected, enabled, level 0-4, rssi, ssid?, link_speed, frequency }`; `null` als het toestel via de netwerkkabel internet heeft (zoals EventVOX-Pi), dan ook geen `webkiosk-wifi` |
| `getNetwork()` | JSON `{ uplink: ethernet\|wifi\|mobile\|null, ethernet: { connected, speed_mbps? }\|null, mobile: { connected, sim, type? (2G\|3G\|4G\|4G+\|5G), level? 0-4, operator?, roaming }\|null }`; via de kabel toont de scanterminal een kabel-icoon in plaats van de wifi-balkjes, via mobiel de balkjes met 4G/5G; `mobile` null zonder modem (TC51) |
| `hasScanner()`, `hasCamera()` | boolean: een eigen barcodescanner (Zebra: DataWedge meldt een scanner die geen camera is, `ENUMERATE_SCANNERS` → `dw_scanners`, onbekend telt als scanner; Sunmi: pakket `com.sunmi.scanner`); een camera (`FEATURE_CAMERA_ANY`). De scanterminal toont met `camera=auto` alleen zonder scanner een cameraknop; zonder `hasScanner()` (oude app) geen camera |
| `getSerial()`, `getDeviceInfo()` | serienummer; JSON `{ serial, model, manufacturer, android, sdk, build, appVersion }` |
| `vibrate(pattern)` | trillen (JSON-array of getal, zoals `navigator.vibrate`) |
| `getStatus()` | JSON voor de heartbeat: `{ version, channel, uptime_s, crashes, last_crash_at, app_crashes, last_app_crash_at?, nfc_restarts, clock_skew_s, settings_version, command_done, orientation, webview? (Chrome-versie van de WebView, zoals 138.0.7204.179), nfc { available, enabled, mode, tags, fallback_tags, last_tag_at?, error? } (tellers sinds de start, geen UID), wifi, ethernet? { connected, speed_mbps? } (alleen met een netwerkpoort), uplink? (ethernet|wifi|mobile), mobile? (zoals in `getNetwork`, alleen met een modem), wifi_version (altijd, ook leeg: de backend stuurt `kiosk_wifi` alleen als dit veld er is), wifi_result?, update { checked_at, result }, location?, log? }`; `location` `{ lat, lon, accuracy_m, provider, at, wifi { ssid, bssid, rssi } }` alleen in de 10 minuten na Zoek mij; `log` alleen de eerste keer na `requestDiagnostics()` |
| `requestDiagnostics()` | het logboek gaat mee met de volgende `getStatus()` |
| `command(json)` | opdracht uit EventVOX `{ id, command: reload\|restart\|update\|locate\|refresh_screen }` (`refresh_screen`: Scherm opfrissen, `ScreenRefresh`: hoogstens 3 uur wisselende kleuren op volle helderheid tegen beeldretentie; een tik, toets, scan of tag stopt het); elke id één keer (`last_command_id`), gemeld als `command_done` in `getStatus()` |
| `applySettings(json)` | instellingen uit EventVOX `{ version, values }`; elke versie één keer, via `applySetting()` (nooit `url`, `pin`, `update_url`) |
| `setAdminKey(hex)` | sleutel van beheer-QR-codes (64 hex), versleuteld in `TokenVault` |
| `setWifiProfiles(json)` | wifi-netwerken uit EventVOX (admin-tenant) `{ version, networks: [{ ssid, security WPA\|WEP\|OPEN, password, hidden, priority }] }`; alleen een andere versie, alleen als device owner; haalt alleen eerder uit EventVOX gekregen netwerken weg (`wifi_ev_ssids`), nooit die uit het config-bestand of een wifi-QR-code |

**Events** op `window`: `webkiosk-nfc` `{ uid, uidHex, techs, ndef: [{type, value}] }`, `webkiosk-scan`
`{ data, symbology }`, `webkiosk-battery` (zoals `getBattery`), `webkiosk-wifi` (zoals `getWifi`), `webkiosk-network`
(zoals `getNetwork`, alleen op een toestel met een modem, bij een andere stand); ook als functies
`window.onWebKioskNfc` / `onWebKioskScan` / `onWebKioskBattery` / `onWebKioskWifi` / `onWebKioskNetwork`.

**De app levert zelf** (vóór de scripts van de pagina, bij `onPageStarted`/`onPageCommitVisible`/`onPageFinished`):
`navigator.getBattery()` (altijd die van de app; `chargingTime` Infinity, zodat een volle accu aan de lader niet als
"geen accu" telt) en `navigator.vibrate()` (de trilmotor; een WebView trilt anders alleen na een tik).

**Scans en NFC** komen standaard als **toetsaanslagen + Enter** in de pagina (`typeText`), zoals een scanner-toetsenbord:
de scanterminal hoeft niets van de app te weten. Codes die met `WIFI:` of `EVXADMIN:` beginnen gaan nooit naar de pagina
(wifi-QR-code; beheer-QR-code `EVXADMIN:<verloop>.<HMAC-SHA256 hex>`, offline gecontroleerd met de sleutel uit `setAdminKey`).

**Backend-velden die hiervan afhangen** (Voxxie/eventvox-backend, `Helpers\Terminals`): heartbeat `battery`,
`battery_pack` (migratie 130), `kiosk_status` + `log` en antwoord `kiosk_diagnostics` (migratie 131), antwoord
`kiosk_command`, `kiosk_settings` en `kiosk_admin_key` (migratie 132; de scanterminal geeft ze door aan `command()`,
`applySettings()` en `setAdminKey()`), `kiosk_wifi` (migratie 135, `setWifiProfiles()`); de backend
laat onbekende velden en foute waarden vallen, nooit een fout. Een veld toevoegen aan `getStatus()`: eerst in
`Terminals::kioskStatus()` (anders wordt het weggegooid), dan in de frontend tonen.

**Terminal-identiteit**: de scanterminal bewaart zijn token in `localStorage['eventvox.terminal.token']`. De app
bewaart een versleutelde kopie (met het adres) en zet die terug als de opslag verloren is (cache gewist, beschadigd),
waarna de pagina één keer herlaadt. Verdwijnt een teruggezet token binnen 10 minuten weer (EventVOX trok de terminal
in), dan vervalt de kopie. Verander die sleutelnaam nooit zonder de frontend mee te nemen.

## Gedrag dat bewust zo is

- Beheerscherm: 10× tikken op dezelfde plek (max 0,7 s ertussen) + PIN; 5× fout = 1 min geblokkeerd; staat de PIN nog
  op de standaard 1234, dan eerst een eigen PIN kiezen (1234 wordt geweigerd). Sluit na 3 min zonder aanraking.
- Updates: 1 minuut na de start en handmatig (`update_check_hours` = 0). Automatisch installeren (`Policies.installWaitReason()`)
  pas na 2 minuten zonder aanraking, een uur zonder scan of tag (`lastScanWallAt`: NFC, DataWedge, Enter van een
  toetsenbord-scanner), en aan de lader of 's nachts (00–06); wacht hij al 24 uur, dan zonder lader/nacht. Via mobiel internet nooit automatisch (ook niet na 24 uur), alleen met `update_mobile`. Waarom hij
  wacht staat in `update_last_result` (*nieuw: x (wacht: …)*). `updateNow()` en *Nu installeren* wachten niet.
  Een installatie die loopt houdt `updateBusy` aan tot Android de app vervangt (hoogstens 3 min, `updateBusyReset`): een
  tweede installatie van dezelfde versie liet de app drie keer kort na elkaar starten, waarna NFC niet las.
- Offline 30 s: balk "Je bent offline" met knop "Netwerk toevoegen" (blokkeert de pagina niet; offline scannen gaat door).
  Een wifi-QR-code werkt buiten het beheerscherm alleen zonder netwerk.
- Toetsen die het begin van `WIFI:` vormen worden max 100 ms vastgehouden (een mens typt trager dan een scanner) en
  anders in volgorde doorgestuurd.
- NFC na slaapstand: reader mode opnieuw bij scherm aan, ontgrendelen, focus en NFC aan (+ tweede poging na 1,5 s).
- NFC na een herstart van het toestel: de NFC-dienst kan later klaar zijn dan de app. `nfcAdapter()` vraagt de adapter
  bij elke poging opnieuw (nooit eenmalig in `onCreate`), en de eerste 2 minuten na het starten wordt de lezer nog een
  paar keer aangezet (`NFC_STARTUP_SECONDS`). `NfcAdapter.getDefaultAdapter(this)` alleen is niet genoeg: Android
  onthoudt per Activity het eerste antwoord (`NfcManager`), ook "geen NFC"; daarom `findNfcAdapter()` met
  `NfcAdapter.getNfcAdapter(Context)` via reflectie, `nfcFind` elke minuut zolang het toestel NFC heeft en de adapter er
  niet is, en de lezer aan zodra hij gevonden is. Startte de app in de eerste 5 minuten na het opstarten van het toestel
  (`nfcBootStart`) of was er bij het starten geen NFC (`nfcMissingAtStart`), dan start de app 10 s nadat NFC er is één keer
  opnieuw (`restartOnceForNfc()`, één keer per opstart: `nfc_late_restart_boot` + `nfc_late_restart_elapsed`): op een
  TC51 ging de lezer na een herstart van het toestel zonder fout aan, ook met NFC op tijd, maar kwam er geen tag binnen tot
  de app opnieuw startte (waarschijnlijk zag de NFC-dienst niet dat de app vooraan stond: die volgt alleen wijzigingen na
  zijn eigen start). Tot die herstart blijft het opstartscherm staan (`bootHold`, `startBootHold()`, tekst via
  `setSplashText()`; `loadHome()` doet dan niets): wachten op NFC hoogstens 30 s en alleen met NFC op het toestel, daarna
  de herstart, en na de herstart nog 3 s (Android start het startscherm zelf, de geplande start vervangt dat). Het eerste
  aanzetten van de lezer staat in het logboek (*NFC-lezer aan*). Een mislukte start en *NFC staat uit* komen in het logboek (alleen als de
  fout verandert).
- NFC uit op het toestel (een Sunmi: standaard uit): `switchNfcOn()` zet het aan via de verborgen `NfcAdapter.enable()`
  (reflectie), alleen met `WRITE_SECURE_SETTINGS` (alleen te geven via adb: `provision.*` doet `pm grant` en
  `svc nfc enable`; ook een device owner kan het niet), hoogstens elke 30 s, nooit bij `nfc_mode=off`.
- NFC-vangnet: naast reader mode staat `enableForegroundDispatch` aan (in `startNfcForced`, uit in `onPause`). Stond
  reader mode toch niet aan (het toestel piept, de pagina krijgt niets), dan komt de tag via `onNewIntent`
  (`tagFromAndroid`) alsnog in `handleTag`, en gaat de lezer opnieuw aan. Geen UID in het logboek.
- Accu: `batteryReceiver` gaat alleen verder bij een andere `Battery.quickSig()` (niveau, laden, lader, gezondheid); `batteryNow()` rekent de JSON één keer per melding uit.
- Crash van de pagina (`onRenderProcessGone`): nieuwe WebView; 3× binnen een minuut: 30 s wachten.
- Crash van de app zelf: `installCrashGuard()` (eerste regel na `prefs` in `onCreate`) zet soort fout + plek in de
  code in het logboek (nooit de fouttekst), telt `app_crashes`/`app_crash_at` (in `getStatus()` als `app_crashes`,
  `last_app_crash_at`) en start de app via de AlarmManager na 1,5 s (3× binnen een minuut: 30 s).
- Controle of de pagina leeft, ook zonder slaapstand (`liveCheck`, elke 5 min, alleen na 1 min rust met het scherm aan
  en zonder beheer-/netwerkscherm, 10 s de tijd). Geheugen krap (`onTrimMemory`): in het logboek; heel krap en rustig:
  `clearCache(false)`.
- NFC: `FLAG_READER_SKIP_NDEF_CHECK` tenzij `readNdef()` (`nfc_keyboard_value=ndef` of `nfc_read_ndef`); dan is
  `ndef` in `webkiosk-nfc` leeg (het veld blijft). `nfc_sound` (standaard false): zonder `FLAG_READER_NO_PLATFORM_SOUNDS` alleen met `nfc_sound=true`.
- Na de slaapstand (scherm aan, ontgrendelen, terug na > 1 min): `wakeCheck()` vraagt de pagina een teken van leven; geen
  antwoord binnen 3 s of een lege pagina: nieuwe WebView, anders alleen opnieuw tekenen (tegen een wit scherm). Bij
  het starten staat de WebView-versie in het logboek.
- Nachtelijk herladen (standaard 04:00–07:00, alleen na 5 min rust, met het scherm aan en met netwerk; anders die nacht niet), volume vast (standaard uit; aan: volumeknoppen afgevangen in
  `dispatchKeyEvent` en elke volumewijziging teruggezet; **nooit** `DISALLOW_ADJUST_VOLUME`: dat dempt het hoofdvolume),
  dimmen (alleen met "scherm altijd aan", na 2 min naar 15%).
- Meldingen bovenaan (`bannerBox`, tikken gaan erdoor): accu bijna leeg (`low_battery`, 15%), klok wijkt > 2 min af
  (HEAD naar de website, Date-header; als device owner `setAutoTimeRequired`), offline met knop, en vast de WebView te
  oud (`Policies.webViewTooOld()`: onder Chrome 80, `WEBVIEW_MIN`; de scanterminal gebruikt `?.` en `??`, start daar niet).
- Camera (`onPermissionRequest`, `cameraRequest`): alleen `RESOURCE_VIDEO_CAPTURE` en alleen voor de host van `url` via
  https (`Policies.cameraAllowed()`), al het andere `deny()`. Device owner: `CAMERA` via `setPermissionGrantState`;
  anders `requestPermissions` (code 2, `pendingCamera`).
- Locatie alleen na **Zoek mij** (hoogstens 60 s GPS/netwerk, stopt bij ±20 m), 10 minuten meegestuurd; EventVOX
  bewaart alleen de laatste, 24 uur (migratie 133). Nooit zomaar of periodiek een locatie vastleggen: het toestel wordt door
  een persoon gedragen. Geen coördinaten in het logboek.
- Instellingen uit EventVOX gelden één keer per versie; een latere wijziging op het toestel blijft tot EventVOX een
  nieuwe versie stuurt. Een nieuwe instelling die EventVOX mag zetten: ook in `Terminals::KIOSK_SETTINGS` (backend) en
  het formulier in de frontend.

## Testen

Er is hier geen toestel of emulator; wat in Android zelf gebeurt, wordt op een echte TC51 getest (zeg dat eerlijk).
Wel te testen, en **`tests/run.sh` doet dat allemaal** (ook in CI, `.github/workflows/check.yml`, bij elke pull request
en op main; houd hem groen en breid hem uit bij nieuw gedrag):
- **Bouwen**: `./build.sh` (met een tijdelijke keystore), en `aapt dump badging` voor versie, rechten en naam.
- **Pure Java** (bv. `WifiProfiles.parseQr`): compileren met `android.jar` op het classpath en draaien met `java`,
  zolang de code geen Android-methoden aanroept.
- **Beheer- en netwerkscherm** (`assets/`): openen in Chromium (Playwright) met een nagebootste `window.Kiosk` /
  `window.WifiQr`, en schermafbeeldingen op 360×640 maken.
- **JavaScript die de app in de pagina zet** (batterij, trillen): in Chromium tegen de echte scanterminal van
  eventvox-frontend (`tests/browser/harness.mjs` daar: `startFrontend`, `mockApi`), met een nagebootste `WebKiosk`.
- **Proef op Android** (`tests/android-test.sh`, workflow `android-test.yml`; altijd vóór een release via *Release maken*,
  bij een PR die `app/` of `build.sh` raakt alleen met het label `android-proef` of met de hand):
  de APK in een Android 8.1-emulator (API 27, KVM op GitHub), met een testpagina via de intent-extra `url`. Gecontroleerd:
  alle methoden van `window.WebKiosk`, `getDeviceInfo()`/`getStatus()`/`getBattery()`/`getNetwork()`, de user agent,
  `navigator.getBattery()`/`vibrate()`. Schermafbeelding en logcat als artifact. Niet: NFC, DataWedge, device owner,
  stil bijwerken (die blijven op een echte TC51). Lokaal alleen met een emulator en KVM.
- Schermafbeeldingen voor de README staan in `screenshots/`.

## Documentatie

`README.md` is de handleiding voor de beheerder (Nederlands). Werk die bij bij elke zichtbare wijziging, net als
`webkiosk.properties` bij een nieuwe instelling.
