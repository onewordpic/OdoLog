# Changelog

OdoLog is no longer shipped as a ready-made `.ipa`. To install a version, [build your own IPA](README.md#-build-your-own-ipa).

## 1.3.1 — Reserve & Home Assistant (2 December 2026)

### Reserve
- **Reserve button on the Home fuel card**, for cars and bikes. Tap it when the orange low-fuel light comes on or the bike hits reserve, enter the odometer (already filled in), and OdoLog counts down the km left.
- On reserve, the **fuel bar and the Drive dashboard gauge drop to the last segment**, and km left counts down from the reserve litres instead of the old estimate. The Home banner, Garage badge and reminders follow the same countdown.
- Set how much fuel is left when the light comes on in **Edit vehicle** (about 6 L for cars and 1.5 L for bikes if blank). Logging your next fill clears it, or tap the button again.
- Only bikes with **Has reserve tap** on measure mileage reserve to reserve. For everything else reserve just drives the countdown, so km/L is unchanged.

### Home Assistant
- **Settings ▸ Advanced ▸ Home Assistant** posts each vehicle's last fill and its cost, this and last month's spend, km/L, km to empty, fuel left, tank % and refuel-by odometer to a Home Assistant webhook whenever they change. Off until you add a URL.
- Ready-made package with sensors and a low-fuel notification: [`homeassistant/odolog.yaml`](homeassistant/odolog.yaml). See [Home Assistant](README.md#-home-assistant).

### Fixes
- Reserve icons in Garage, the Log fuel menu and the Home banner were blank.
- You can mark reserve at exactly your last odometer reading.

### Building
- New [`scripts/build-ipa.sh`](scripts/build-ipa.sh) builds an unsigned `.ipa` to sideload.

## 1.3 — Smarter fuel (27 November 2026)

### Fuel level
- Optionally read the gauge after a fill (needle in eighths for cars, bars for bikes). The Home fuel bar starts from that reading instead of assuming a full tank.
- **Check fuel:** tap the Fuel card any time between fills, enter the odometer and where the gauge sits, and the bar follows your gauge from there.
- Every gauge reading teaches OdoLog your real km/L.

### Faster logging
- **Read from dash photo:** the odometer fills itself in from a photo of the dash, on the phone.
- **NFC tags** and a "Log fuel for vehicle" Shortcuts action open straight to a vehicle's fuel log.
- Log fuel puts the tank gauge right under the odometer.

### Driving
- **Auto-connect and record:** OdoLog connects when your OBD adapter powers on, records drives above 8 km/h and saves them as trips, even with the app closed.
- **Live Activity:** speed, gear, distance and time in the Dynamic Island and on the Lock Screen.

### Service, account and look
- Kilometre-based services are forecast from how far each vehicle usually goes in a day.
- Runs on your own Supabase server; sign in with a username and password.
- New app icon; Dark and AMOLED look different everywhere; Settings ▸ Advanced ▸ Clean up removes fills logged twice.

## 1.2 — Brand-new look (26 November 2026)

- **New design:** true black with a lime accent, bigger numbers and calmer cards throughout.
- **New tab bar:** a floating pill with a round lime Log fuel button (long-press to pick a vehicle or set reserve).
- **New Home:** your vehicle front and centre with a studio photo, cards for fuel left, km/L, odometer, cost per km and this month's spend, quick actions, and a **Coming up** list of insurance, PUC and service dates.
- **Drive dashboard:** full-screen speed, trip and fuel estimate. With OBD: exact speed, RPM and your current gear, plus a g-meter for an upright vent mount.
- **OBD tab:** Bluetooth LE ELM327 adapters for live gauges, fault codes (read and clear), drive recording saved as trips, and the odometer filled in when logging fuel. Demo mode included.
- **Service & documents:** service reminders by km or months, and expiry alerts for insurance, PUC and more.
- **Forgot password:** reset from the sign-in screen.
- **Keyboard:** tap anywhere to dismiss; number pads get a Done button.

## 1.1

- **Reserve odometer prompt:** switching a bike to reserve asks for the odometer reading at that moment.
- **Auto return to main tank:** a refuel of ₹100 or more on a bike that is on reserve puts it back on the main tank.
- **Accurate mileage:** km/L uses the exact distance and litres between reserve points; unusual entries are left out with a reason.
- **Entry checks:** odometer typos and litres that don't match the amount are flagged.
- **Reliable pull-to-refresh**, **Siri and Shortcuts**, and a steadier Home card.
