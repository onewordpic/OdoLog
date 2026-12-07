import SwiftUI

private struct ChangelogRelease: Identifiable {
    var id: String { date }
    var date: String
    var title: String
    var groups: [ChangelogGroup]
}

private struct ChangelogGroup: Identifiable {
    var id: String { title }
    var title: String
    var items: [String]
}

struct ChangelogView: View {
    private let releases: [ChangelogRelease] = [
        ChangelogRelease(
            date: "7 December 2026",
            title: "Your car in Home Assistant",
            groups: [
                ChangelogGroup(title: "Home Assistant", items: [
                    "Your car now shows up in Home Assistant as its own device, named after it, with proper units and icons. No YAML needed: in Settings ▸ Advanced ▸ Home Assistant, enter your Home Assistant address, paste a long-lived token once and tap Register car.",
                    "Live OBD while you drive: speed, RPM, throttle, engine load, boost, temperatures, air flow, battery voltage and every other reading your adapter supports, sent in one batch every 15 seconds (you can change it).",
                    "Car state: parked, idling or driving, engine running, warm-up done, turbo cool-down and OBD connected, as soon as they change. When the adapter disconnects, live readings show as unavailable instead of freezing.",
                    "A trip summary when each drive ends: distance, time, average and top speed, max boost, max coolant, idle time, and start and end.",
                    "Fuel and costs, odometer and distance since your last fill, battery at start and while running with a low-battery warning, trouble codes, next service and document expiry.",
                    "Optional parked location for a Home Assistant map (off by default; needs “Always” location access).",
                    "Turn each group on or off, send a test, and see when it last synced. Updates made offline wait and go out in order; live readings older than 10 minutes are dropped, trips and fills are always kept. Nothing is sent while parked unless something changes.",
                    "The older webhook still works, so your existing automations keep running.",
                ]),
            ]
        ),
        ChangelogRelease(
            date: "2 December 2026",
            title: "1.3.1 — Reserve & Home Assistant",
            groups: [
                ChangelogGroup(title: "Reserve", items: [
                    "Reserve button on the Home fuel card, for cars and bikes. Tap it when the orange low-fuel light comes on or the bike hits reserve, and OdoLog counts down the km left.",
                    "On reserve the fuel bar and the Drive dashboard gauge drop to the last segment, and km left counts down from the reserve litres instead of the old estimate.",
                    "Set how much fuel is left when the light comes on in Edit vehicle (about 6 L for cars and 1.5 L for bikes if you leave it blank). Logging your next fill clears it.",
                    "Only bikes with “Has reserve tap” on measure mileage reserve to reserve; for everything else reserve just drives the countdown.",
                ]),
                ChangelogGroup(title: "Home Assistant", items: [
                    "Settings ▸ Advanced ▸ Home Assistant sends each vehicle’s last fill and its cost, monthly spend, km/L and km to empty to your Home Assistant whenever they change. A ready-made package is in the homeassistant folder on GitHub.",
                ]),
                ChangelogGroup(title: "Fixes", items: [
                    "Reserve icons in Garage, the Log fuel menu and the Home banner were blank.",
                    "You can mark reserve at exactly your last odometer reading.",
                ]),
            ]
        ),
        ChangelogRelease(
            date: "27 November 2026",
            title: "1.3 — Smarter fuel",
            groups: [
                ChangelogGroup(title: "Fuel level", items: [
                    "Optionally read the gauge after a fill: needle in eighths for cars, bars for bikes. The fuel bar on Home now starts from that reading instead of assuming a full tank.",
                    "Check fuel: tap the Fuel card any time between fills, enter the odometer and where the gauge sits, and the bar follows your gauge from there.",
                    "Every gauge reading teaches OdoLog your real km/L, so the estimate gets steadier the more you check.",
                ]),
                ChangelogGroup(title: "Faster logging", items: [
                    "Read from dash photo: take or pick a photo of the dash and the odometer fills itself in. It all happens on the phone.",
                    "NFC tags: each vehicle has a link (Edit vehicle ▸ NFC tag) to write to a tag, or use the new “Log fuel for vehicle” Shortcuts action. Tapping it opens straight to that vehicle’s fuel log.",
                    "Log fuel puts the tank gauge right under the odometer, with brand and notes below it.",
                ]),
                ChangelogGroup(title: "Driving", items: [
                    "Auto-connect and record (OBD tab): OdoLog connects when your adapter powers on with the ignition, records drives above 8 km/h and saves them as trips, even with the app closed.",
                    "Live Activity: speed, gear, distance and time in the Dynamic Island and on the Lock Screen while you drive.",
                    "The OBD tab now defaults to your car.",
                ]),
                ChangelogGroup(title: "Service", items: [
                    "Kilometre-based services are forecast from how far each vehicle usually goes in a day, so the alert arrives on time even if you don’t open OdoLog.",
                ]),
                ChangelogGroup(title: "Account", items: [
                    "OdoLog now runs on its own server instead of Lovable's. Sign in with a username and password; no sign-up or emails.",
                ]),
                ChangelogGroup(title: "Look & clean-up", items: [
                    "New app icon: a fuel gauge in lime on black.",
                    "Dark and AMOLED now look different everywhere: Dark is a warm dark grey; AMOLED puts true-black cards on a colour gradient, including settings and every sheet.",
                    "Settings ▸ Advanced ▸ Clean up removes fills that were logged twice.",
                ]),
            ]
        ),
        ChangelogRelease(
            date: "26 November 2026",
            title: "1.2 — Brand-new look",
            groups: [
                ChangelogGroup(title: "New design", items: [
                    "A completely new look: true black with lime, bigger numbers and calmer cards.",
                    "New floating tab bar with a round lime Log fuel button beside it. Long-press it to pick a vehicle or set reserve.",
                ]),
                ChangelogGroup(title: "New Home", items: [
                    "Your vehicle front and centre, with a studio photo for the i20. Tap its name to switch vehicles.",
                    "At-a-glance cards for fuel left, km/L, odometer, cost per km and this month’s spend.",
                    "Quick actions for refuel, service, trip, and reserve or Drive.",
                    "Coming up: insurance, PUC and service due dates across your vehicles, most urgent first.",
                ]),
                ChangelogGroup(title: "Drive dashboard", items: [
                    "A full-screen driving dashboard with large speed, trip distance and a fuel estimate.",
                    "With OBD connected: exact speed, RPM and your current gear, learned from your own driving.",
                    "G-meter from the phone’s motion sensors, made for an upright vent mount. Double-tap it at a stop to zero.",
                ]),
                ChangelogGroup(title: "OBD", items: [
                    "New OBD tab for Bluetooth LE ELM327 adapters: live gauges, battery voltage and fuel level.",
                    "Read and clear check-engine fault codes, with plain-English descriptions.",
                    "Record a drive and save it as a trip. Fill the odometer from OBD when logging fuel.",
                    "Demo mode to try it without a car.",
                ]),
                ChangelogGroup(title: "Service & documents", items: [
                    "Service reminders by kilometres or months, and expiry alerts for insurance, PUC and other documents.",
                ]),
                ChangelogGroup(title: "Account", items: [
                    "Forgot password? on email sign-in. The reset link opens OdoLog so you can set a new password.",
                ]),
                ChangelogGroup(title: "Fixes", items: [
                    "Tap anywhere to close the keyboard. Number pads get a Done button.",
                ]),
            ]
        ),
        ChangelogRelease(
            date: "3 October 2026",
            title: "1.1",
            groups: [
                ChangelogGroup(title: "Home", items: [
                    "Switching to reserve now asks for your odometer reading.",
                    "Refuelling ₹100 or more—or updating your latest fill—returns your bike to the main tank automatically.",
                    "Long-press Log fuel to set or clear reserve for a bike.",
                    "Set or clear reserve while logging fuel.",
                ]),
                ChangelogGroup(title: "Mileage", items: [
                    "Mileage now uses exact distance and litres between reserve points.",
                    "Unusual entries are left out instead of skewing your km/L.",
                    "You can see why an entry was skipped.",
                    "Suspicious fuel entries now get a quick on-device check.",
                    "Reserve stretches cleared without a refuel are skipped.",
                ]),
                ChangelogGroup(title: "Siri", items: [
                    "New: say “Log fuel in OdoLog” or “What’s my mileage in OdoLog”.",
                    "Say “Set reserve in OdoLog” to switch a bike to reserve.",
                ]),
                ChangelogGroup(title: "Reliability", items: [
                    "Pull to refresh now updates fills, fuel prices, and weather together.",
                    "It works quietly offline and syncs when you’re back online.",
                ]),
                ChangelogGroup(title: "Fixes", items: [
                    "Fixed: pull to refresh no longer shows a false error.",
                    "Fixed: the screen no longer jumps when you toggle reserve.",
                ]),
            ]
        ),
        ChangelogRelease(
            date: "10 September 2026",
            title: "1.0",
            groups: [
                ChangelogGroup(title: "Home", items: [
                    "Date and greeting sit next to your avatar without a large empty gap.",
                    "Weather (icon and temperature) can appear next to the date when your fuel city is set. If it can’t load, it stays hidden.",
                    "Tap Log fuel to log the last vehicle you filled. Long-press to pick from all your fuel vehicles.",
                    "Sync this garage can be closed with the X. Sign-in stays in Settings.",
                ]),
                ChangelogGroup(title: "Mileage", items: [
                    "Each vehicle can store a claimed km/L (the catalog can fill it in).",
                    "km/L only appears when there’s enough data (reserve bikes: 2 stretches; others: 3 fill-to-fill intervals). Until then it shows Not enough data.",
                ]),
                ChangelogGroup(title: "Look & settings", items: [
                    "AMOLED appearance (true black).",
                    "Logging: default vehicle and strict odometer (blocks a lower reading, offers edit previous fill).",
                    "Advanced: reset selected data (guest = this phone, signed-in = cloud).",
                ]),
                ChangelogGroup(title: "Reliability", items: [
                    "Signed-in mode keeps last data on the phone without Wi-Fi. New fills save locally and sync when you’re back online.",
                    "Fuel rates and weather keep the last good values if the network is down.",
                ]),
                ChangelogGroup(title: "Fixes", items: [
                    "Opening a vehicle from Garage no longer freezes the screen.",
                ]),
            ]
        ),
    ]

    var body: some View {
        List {
            ForEach(releases) { release in
                Section {
                    ForEach(release.groups) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(group.title)
                                .font(.subheadline.weight(.semibold))
                            ForEach(group.items, id: \.self) { item in
                                HStack(alignment: .top, spacing: 8) {
                                    Text("•")
                                        .foregroundStyle(.secondary)
                                    Text(item)
                                        .font(.subheadline)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(release.title)
                        Text(release.date)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textCase(nil)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .fontDesign(.rounded)
        .background { DashBackdrop() }
        .navigationTitle("What’s new")
        .navigationBarTitleDisplayMode(.inline)
    }
}
