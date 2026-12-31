import SwiftUI

/// The app's only screen.
struct ContentView: View {
    @ObservedObject private var store = Store.shared
    @ObservedObject private var monitor = ParkingMonitor.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var isTesting = false

    var body: some View {
        NavigationStack {
            Form {
                onOffSection
                if let parking = store.lastParking { lastParkingSection(parking) }
                testSection
                googleSection
                savedPlacesSection
            }
            .navigationTitle("Parking Reminder")
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { Task { await monitor.refreshProblems() } }
        }
    }

    private var onOffSection: some View {
        Section {
            Toggle("Remind me to pay", isOn: Binding(
                get: { store.isOn },
                set: { on in
                    if on { Task { await monitor.turnOn() } } else { monitor.turnOff() }
                }
            ))
            ForEach(monitor.problems, id: \.self) { problem in
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
            if !monitor.problems.isEmpty {
                Button("Open iPhone Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
        } footer: {
            Text("Keep the app in the background. If you swipe it away in the app switcher, reminders can stop until you open it again.")
        }
    }

    private func lastParkingSection(_ parking: Parking) -> some View {
        Section("Last parked") {
            LabeledContent(parking.placeName ?? "Parked") {
                Text(parking.date, format: .dateTime.weekday().hour().minute())
            }
            switch parking.status {
            case .paid:
                Label("Paid", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .free:
                Label("No payment needed", systemImage: "checkmark.circle").foregroundStyle(.secondary)
            case .waiting:
                Text("Did you pay?").bold()
                answerButton("Yes, I paid", .paid)
                answerButton("Remind me in 5 minutes", .snooze)
                answerButton("Free parking", .free)
                if parking.latitude != nil { answerButton("Never ask here", .never) }
            }
        }
    }

    private func answerButton(_ title: String, _ answer: Reminder.Answer) -> some View {
        Button(title) { Task { await Reminder.shared.handle(answer) } }
    }

    private var testSection: some View {
        Section {
            Button(isTesting ? "Sending…" : "Send a test reminder") {
                isTesting = true
                Task {
                    await monitor.sendTest()
                    isTesting = false
                }
            }
            .disabled(isTesting)
        } footer: {
            Text("Arrives about 5 seconds later, so you can lock your phone. Press and hold the notification to see the answers.")
        }
    }

    private var googleSection: some View {
        Section {
            SecureField("Google Maps API key (optional)", text: $store.apiKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            if let status = store.googleStatus { Text(status).font(.footnote) }
        } header: {
            Text("Google Maps")
        } footer: {
            Text("With a key, the reminder names the parking lot or garage you're near. Without one, you still get the reminder.")
        }
    }

    private var savedPlacesSection: some View {
        Section {
            ForEach($store.savedPlaces) { $place in
                TextField("Name", text: $place.name)
            }
            .onDelete { store.savedPlaces.remove(atOffsets: $0) }
            Button("Never ask where I am now") { Task { await monitor.neverAskHere() } }
        } header: {
            Text("Places where I never pay")
        } footer: {
            Text("For example home or work. Swipe left on a place to remove it.")
        }
    }
}
