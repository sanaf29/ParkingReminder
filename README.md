# Parking Reminder

An iPhone app that notices when you have parked and asks "Did you pay for parking?"

**Status:** first version. The parking logic passes its tests, but the app has not been built in Xcode or tried on an iPhone yet.

## How it works

1. You drive somewhere and get out of the car. If you stay in the car, the app counts you as parked after about 4 minutes.
2. The app asks Google Maps for a parking lot or garage within 100 metres.
3. You get "Did you pay for parking?", with the name of the lot if Google found one. You are asked even if Google finds nothing, because street parking is rarely listed.
4. Press and hold the notification to answer:
   - **Yes, I paid** ends the reminder.
   - **Remind me in 5 minutes** asks again.
   - **Free parking** skips it this time.
   - **Never ask here** skips this place from now on, for example home.

## Structure

| Part | File | What it does |
|---|---|---|
| Parking detector | `Logic/ParkingDetector.swift` | Decides when a drive has ended in parking |
| Monitor | `ParkingMonitor.swift` | Reads the iPhone's location and motion, and runs the steps above |
| Google Maps check | `Logic/GoogleParkingLookup.swift` | Asks Google for the nearest parking |
| Reminder | `Reminder.swift` | Sends the notification and handles your answer |
| Saved data | `Store.swift` | Remembers your last parking, saved places and settings, on the phone only |
| The screen | `ContentView.swift` | On/off switch, last parking, test button, Google key, saved places |
| Start-up | `ParkingReminderApp.swift` | Starts the app, also when iOS wakes it in the background |

These files are in the `ParkingReminder` folder. `Tests` checks the detector and the Google part.

## Put it on your iPhone

You need a Mac with macOS 26.6 or later for the current Xcode (27.3), and an iPhone with iOS 17 or later.

1. Install **Xcode** from the Mac App Store. It is free, but a large download. Open it once and let it finish installing, including iOS support if it asks.
2. Unzip this project and double-click `ParkingReminder.xcodeproj`.
3. In Xcode's settings, open the accounts page and sign in with your Apple Account.
4. Click the blue **ParkingReminder** icon at the top left, then **Signing & Capabilities**. Under **Team**, choose your name.
5. Connect your iPhone with a cable and tap **Trust** on the phone.
6. On the iPhone, turn on **Settings > Privacy & Security > Developer Mode**. The phone restarts.
7. At the top of Xcode, choose your iPhone, then press the ▶ button.
8. If the iPhone says the developer is not trusted, go to **Settings > General > VPN & Device Management**, tap your account and trust it. Then open the app.

In the app:

1. Turn on **Remind me to pay**. Allow notifications and motion. For location, choose **Allow While Using App**, then **Change to Always Allow**.
2. If you see an orange warning, tap **Open iPhone Settings** and fix what it says.
3. Tap **Send a test reminder** and lock your phone. It arrives about 5 seconds later.
4. At home, tap **Never ask where I am now**.

## Add Google Maps (optional)

The reminder works without this. With it, the reminder names the parking lot.

1. Go to [Google Cloud](https://console.cloud.google.com/) and create a project. Google requires billing to be turned on. The first 5,000 parking lookups each month are free, and the app makes one each time you park.
2. Search for **Places API (New)** and enable it.
3. Create an API key. Restrict it to **Places API (New)**, and to the iOS app `com.sanaf29.parkingreminder`. If you change the app's bundle identifier in Xcode, use the new one here.
4. Paste the key into the app and send a test reminder. The app shows whether Google accepted the key.

Keep the key private. Don't put it in the code or in a message.

## Good to know

- **It stops after 7 days with a free Apple Account.** Connect the phone and press ▶ in Xcode to renew it. The paid Apple Developer Program (US$99 a year) avoids the weekly renewal.
- **Don't swipe the app away** in the app switcher. iOS may then stop waking it until you open it again.
- **It can't tell your car from a bus or someone else's car**, so it asks after those rides too.
- **It can be late or miss a very short drive**, because iOS decides when to wake the app.
- **It uses GPS while you drive**, so it uses some battery then.
