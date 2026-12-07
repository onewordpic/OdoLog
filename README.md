# OdoLog 🚗⛽

OdoLog is an iOS app built with Swift and SwiftUI that tracks the real fuel efficiency of your bikes and cars from manual fuel logs. **Current version: 1.3.1 — Reserve & Home Assistant**

[![Home Screen](home.PNG)](home.PNG) [![Analytics](analytics.PNG)](analytics.PNG) [![Change Log](changelog.PNG)](changelog.PNG)

## ✨ What's new in 1.3.1

- **Reserve button** on the Home fuel card for cars and bikes: tap it when the low-fuel light comes on or you hit reserve, and the fuel bar, Drive gauge and km left switch to a reserve countdown.
- **Home Assistant:** your car as a Home Assistant device with live OBD, trips, fuel, odometer, health and optional parked location; or the older webhook with each vehicle's fuel stats.
- **Build it yourself:** OdoLog is no longer shipped as an `.ipa`; build your own with one script (below).

Full history in [CHANGELOG.md](CHANGELOG.md).

## ✨ Key Features

### 🏠 Home Dashboard
- **Dynamic Header:** date and greeting sit next to your avatar.
- **Live Weather:** shows weather and temperature when your fuel city is set, and hides if unavailable.
- **Quick Actions:** tap **Log fuel** for your last filled vehicle, or long-press to choose any vehicle in your garage.
- **Offline Resilience:** cached data stays available, new fills save locally and sync when you're back online.

### 📊 Mileage & Analytics
- **Smart km/L:** reserve bikes need 2 reserve stretches, other vehicles need 3 fill-to-fill intervals. The result is total km divided by total litres, not an average of averages.
- **Sanity checks:** stretches with bad odometer values, missing fuel, broken history, or an impossible km/L are excluded with a reason.
- **Reports:** monthly and yearly breakdowns from the Garage or Analytics tab.
- **Garage badges:** "On reserve" and "Service due" indicators.

### 🗣️ Siri & Shortcuts
- Log fuel, set reserve, and get your mileage with App Shortcuts, for example "Log fuel in OdoLog" or "What's my mileage in OdoLog".

### ⚙️ Look, Settings & Control
- **AMOLED True Black** dark mode.
- **Strict Odometer Controls:** blocks readings lower than the last one, with options to correct the previous fill.
- **Reminders:** local notifications for service dates (3 days before and on the day) and reserve tank reminders.
- **Smart CSV Import:** skips exact duplicates, can replace matching vehicle logs, and shows the import result.

## 🛠️ Built With
- **Swift** / **SwiftUI** / **SwiftData**
- **App Intents** for Siri and Shortcuts
- **Xcode**

## 📱 Build your own IPA

Ready-made `.ipa` files are no longer published. You can build one on any Mac with Xcode and sideload it.

1. **Install Xcode** from the Mac App Store and open it once to finish setup.
2. **Get the code:**
   ```bash
   git clone https://github.com/onewordpic/OdoLog.git
   cd OdoLog
   ```
3. **(Optional) Set up sign-in and sync.** Without this, OdoLog still works and keeps everything on your phone.
   - Create a free project at [supabase.com](https://supabase.com).
   - In Supabase ▸ SQL Editor, paste all of [`supabase/setup.sql`](supabase/setup.sql) and run it.
   - Copy `Secrets.example.xcconfig` to `Secrets.xcconfig` and fill in your project URL and anon key (Supabase ▸ Project Settings ▸ API).
4. **Build:**
   ```bash
   ./scripts/build-ipa.sh
   ```
   The unsigned `.ipa` lands in `build/` (for example `build/OdoLog-1.3.1-build6.ipa`). Pass a folder to put it elsewhere: `./scripts/build-ipa.sh ~/Desktop`.
5. **Install it:**
   - **Sideloadly / AltStore:** connect your iPhone, pick the `.ipa`, and sign it with your Apple ID.
   - **TrollStore:** if your iOS version supports it, install the `.ipa` directly.
6. If asked, trust the developer profile under **Settings ▸ General ▸ VPN & Device Management**, then open the app.

With a free Apple ID, sideloaded apps expire after 7 days; refresh them in Sideloadly or AltStore.

Prefer Xcode? Open `OdoLog.xcodeproj`, pick your own team under Signing & Capabilities for the OdoLog and OdoLogWidgets targets, change the bundle identifiers if Xcode asks, and run on your iPhone.

## 🏠 Home Assistant

### Your car as a device (recommended)

OdoLog registers your car with Home Assistant's Mobile App integration, so it shows up as one device (for example "Hyundai i20") with units, device classes and icons. No YAML needed.

1. In Home Assistant open your profile ▸ **Security** ▸ **Long-lived access tokens** ▸ **Create token**.
2. In OdoLog open **Settings ▸ Advanced ▸ Home Assistant**, enter your Home Assistant address (one the phone can reach away from home), paste the token, tap **Register car** and turn on **Share with Home Assistant**.
3. Choose what to share and tap **Send test**. The device appears under **Settings ▸ Devices & services ▸ Mobile App**.

Entity ids are the device name followed by the sensor name. With a car called "Hyundai i20" you get:

| Group | Entities |
| --- | --- |
| Live OBD (every 15 s while connected) | `sensor.hyundai_i20_speed`, `_rpm`, `_throttle`, `_engine_load`, `_boost`, `_intake_pressure`, `_barometric_pressure`, `_coolant_temperature`, `_intake_air_temperature`, `_air_flow`, `_battery_voltage`, `_fuel_level`, `_oil_temperature`, `_outside_temperature`, `_fuel_rate`, `_engine_run_time`, `_distance_since_codes_cleared`, `_gear` |
| Car state | `sensor.hyundai_i20_car_state` (parked / ignition_on / idling / driving), `binary_sensor.hyundai_i20_engine_running`, `_warm_up_done`, `_turbo_cool_down`, `_obd_connected` |
| Trip summary (when a drive ends) | `sensor.hyundai_i20_last_trip_distance`, `_last_trip_duration`, `_last_trip_average_speed`, `_last_trip_top_speed`, `_last_trip_max_boost`, `_last_trip_max_coolant`, `_last_trip_idle_time`, `_last_trip_fuel_used`, `_last_trip_mileage`, `_last_trip_start`, `_last_trip_end` |
| Fuel and costs | `sensor.hyundai_i20_last_refuel_litres`, `_last_refuel_cost`, `_last_refuel_odometer`, `_last_refuel_date`, `_mileage`, `_range`, `_fuel_left`, `_tank_level`, `_fuel_spend_this_month`, `_cost_per_km` |
| Odometer | `sensor.hyundai_i20_odometer`, `_last_logged_odometer`, `_distance_since_fill` |
| Health | `sensor.hyundai_i20_battery_at_start`, `_battery_while_running`, `binary_sensor.hyundai_i20_low_battery`, `sensor.hyundai_i20_trouble_codes`, `_next_service`, `_next_service_due`, `_next_document_expiry` |
| Parked location (off by default) | `device_tracker.hyundai_i20` |

Live sensors only appear once your car reports them, and go unavailable when the adapter disconnects. Every update carries a `measured_at` attribute, which matters for updates sent late after being offline.

### Webhook (older)

OdoLog can also push fuel stats for every vehicle to a webhook whenever they change. It keeps working alongside the device.

1. Copy [`homeassistant/odolog.yaml`](homeassistant/odolog.yaml) to `<config>/packages/odolog.yaml` and make sure `configuration.yaml` has:
   ```yaml
   homeassistant:
     packages: !include_dir_named packages
   ```
2. Replace `CHANGE-ME-odolog-webhook-id` (it appears twice) with a long random id, for example from `openssl rand -hex 16`, then restart Home Assistant.
3. In OdoLog open **Settings ▸ Advanced ▸ Home Assistant**, scroll to **Webhook (older)**, paste `https://<your-home-assistant>/api/webhook/<your-id>`, turn it on and tap **Send now**.

You get `sensor.odolog_*` sensors for the last refuel cost, date, litres and price, fuel spend this month, distance to empty, fuel left, tank level, mileage and odometer, plus a notification below 60 km to empty. The sensors follow the vehicle Log fuel opens on; the YAML explains how to pin one vehicle. The webhook id works like a password, so keep it private.
