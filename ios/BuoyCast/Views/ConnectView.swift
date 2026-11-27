import SwiftUI

/// First launch (or after "Choose another rower"): find the Pi.
struct ConnectView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var browser = PiBrowser()
    @State private var manual = ""
    @State private var manualError = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if browser.found.isEmpty {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Looking for BuoyCast on your network…")
                                .foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 64)
                    }
                    ForEach(browser.found) { pi in
                        Button {
                            model.choosePi(pi.url)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(pi.name).font(.headline)
                                Text(pi.url.absoluteString).font(.footnote).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                        }
                    }
                } header: {
                    Text("On this network")
                } footer: {
                    Text("Your iPhone and the rower's Raspberry Pi need to be on the same Wi-Fi.")
                }

                Section {
                    TextField("buoycast.local or 192.168.1.40", text: $manual)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .submitLabel(.go)
                        .onSubmit(useManual)
                        .frame(minHeight: 48)
                    Button("Connect", action: useManual)
                        .frame(minHeight: 48)
                        .disabled(manual.isEmpty)
                } header: {
                    Text("Or enter its address")
                } footer: {
                    if manualError { Text("That doesn't look like an address.").foregroundStyle(.red) }
                }
            }
            .navigationTitle("Find your rower")
        }
        .onAppear { browser.start() }
        .onDisappear { browser.stop() }
    }

    private func useManual() {
        guard let url = PiAddress.url(from: manual) else {
            manualError = true
            return
        }
        manualError = false
        model.choosePi(url)
    }
}
