# OdoLog for iPhone

A native SwiftUI app for OdoLog. It uses the same Supabase account as [odolog.online](https://odolog.online), so every iPhone and browser you sign in on shares one set of vehicles, refuels, services and trips. It also talks to Bluetooth LE OBD-II adapters for live engine data.

No third-party packages: Supabase is called over REST, charts use Swift Charts, 3D uses SceneKit and OBD uses CoreBluetooth.

## Run it

1. Open `ios/OdoLog.xcodeproj` in Xcode.
2. Under **Signing & Capabilities**, pick your Team (free Apple ID is fine for your own phones).
3. Choose your iPhone and press **Run** (⌘R). Repeat on each phone.

Sign in with the same email and password you use on the web.

Debug builds accept a `-seedDemo` launch argument (Scheme ▸ Run ▸ Arguments). It fills the on-device store with sample data. It never touches your account.

## Features

| Area | What it does |
|------|--------------|
| Home | Vehicle hero (3D model, photo or symbol), fuel level, km/L, ₹/km, monthly spend, reminders, recent activity |
| Vehicle | Mileage trend (full-tank method, same maths as the web app), refuel/service/trip logs with swipe to delete |
| Drive (OBD) | Live speed, RPM, coolant, load, throttle, oil and intake temps, MAF, MAP, battery voltage, fuel level, odometer |
| Fault codes | Reads stored and pending DTCs with descriptions; clears them |
| Drive recording | Slide to record; distance from speed, fuel used from fuel-rate or MAF; saves as a trip |
| Insights | Monthly spend by fuel/service/tolls, share breakdown, per-vehicle efficiency |
| Reminders | Local notifications a week before and on insurance, PUC and next-service dates |

## Sync

- Signed in: data lives in Supabase. Each device refreshes on launch, when it returns to the foreground, and on pull-to-refresh.
- "Use without an account": data stays on that iPhone only.
- Vehicle photos and 3D models are stored per device. The image URL field syncs.

## OBD adapters

Works with **Bluetooth LE** ELM327 adapters (Vgate iCar Pro BLE, Veepeak OBDCheck BLE, OBDLink CX, anything sold as "BLE" or "iOS"). Classic Bluetooth ELM327s can't be used by iPhone apps.

Odometer comes from PID `A6` when the car supports it. Many cars, especially older ones, don't, so the app falls back to your last logged odometer plus distance driven (shown as "est.").

Use **Try demo mode** on the Drive tab to explore without a car.

## 3D model of your car

Edit a vehicle ▸ **Import 3D model** and pick a `.usdz` (also `.scn`, `.obj`, `.dae`) from Files. It shows as a slowly rotating turntable you can drag to spin. Convert `.glb`/`.fbx` with Apple's free Reality Converter first.

## Layout

| Folder | Contents |
|--------|----------|
| `App/` | Entry point, root view, tab shell |
| `Core/` | Models, Supabase REST client, cloud/local backends, app state, mileage engine, reminders |
| `OBD/` | BLE transport, ELM327 protocol and PID decoding, DTC library, session/polling, demo adapter |
| `Features/` | Screens: Home, Vehicle, Forms, OBD, Insights, Settings, Welcome |
| `UI/` | Theme, gauges, pill tab bar, slide-to-act, vehicle media and 3D view |
