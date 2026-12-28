import Combine
import Foundation
import Observation
import SwiftUI
import UIKit

@MainActor
@Observable
final class WakeModel {
    private(set) var config = WakeConfig.load()
    private(set) var status: PCStatus = .unknown
    private(set) var isSending = false
    private(set) var lastRecord = WakeRecord.load()
    private(set) var detail: String?
    private(set) var successCount = 0
    private(set) var failureCount = 0

    @ObservationIgnored private var statusGeneration = 0
    @ObservationIgnored private var monitorTask: Task<Void, Never>?
    @ObservationIgnored private var isChecking = false

    func reload() {
        let saved = WakeConfig.load()
        if saved != config {
            config = saved
            statusGeneration += 1
            isChecking = false
            status = .unknown
        }
        lastRecord = WakeRecord.load()
    }

    func refreshStatus() async {
        guard !isChecking else { return }
        isChecking = true
        let generation = statusGeneration
        if status == .unknown {
            status = .checking
        }
        let result = await PCReachability.check(ipAddress: config.ipAddress)
        guard generation == statusGeneration else { return }
        isChecking = false
        status = result
    }

    func wake() {
        guard !isSending else { return }
        isSending = true
        detail = nil
        monitorTask?.cancel()
        let current = config

        Task {
            do {
                let result = try await WakeOnLAN.wake(current)
                let record = WakeRecord(date: result.sentAt, succeeded: true, message: result.summary)
                record.save()
                lastRecord = record
                detail = result.detail
                successCount += 1
                isSending = false
                monitorAfterWake()
            } catch {
                isSending = false
                if error is CancellationError { return }
                let record = WakeRecord(date: Date(), succeeded: false, message: error.localizedDescription)
                record.save()
                lastRecord = record
                failureCount += 1
            }
        }
    }

    func apply(_ newConfig: WakeConfig) throws {
        let saved = try newConfig.save()
        didChangeConfiguration(saved)
    }

    func reset() {
        WakeConfig.reset()
        didChangeConfiguration(.default)
    }

    private func didChangeConfiguration(_ newConfig: WakeConfig) {
        config = newConfig
        monitorTask?.cancel()
        statusGeneration += 1
        isChecking = false
        status = .unknown
        detail = nil
        Task { await refreshStatus() }
    }

    private func monitorAfterWake() {
        monitorTask?.cancel()
        monitorTask = Task { [weak self] in
            for _ in 0..<20 {
                do {
                    try await Task.sleep(for: .seconds(3))
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }
                await self.refreshStatus()
                if self.status == .online { return }
            }
        }
    }

    func stopMonitoring() {
        monitorTask?.cancel()
        monitorTask = nil
    }
}

struct ContentView: View {
    @State private var model = WakeModel()
    @State private var showingSettings = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 28) {
                        deviceHeader
                        Spacer(minLength: 12)
                        powerControl
                        Spacer(minLength: 12)
                        deviceDetails
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 20)
                    .frame(maxWidth: 500)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                }
                .refreshable {
                    await model.refreshStatus()
                }
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("Wake PC")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingSettings = true
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                    .disabled(model.isSending)
                }
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView(model: model)
            }
        }
        .sensoryFeedback(.success, trigger: model.successCount)
        .sensoryFeedback(.error, trigger: model.failureCount)
        .task(id: scenePhase) {
            guard scenePhase == .active else {
                model.stopMonitoring()
                return
            }
            model.reload()
            while !Task.isCancelled {
                await model.refreshStatus()
                do {
                    try await Task.sleep(for: .seconds(10))
                } catch {
                    return
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .wakePCDidAttempt).receive(on: RunLoop.main)) { _ in
            model.reload()
        }
    }

    private var deviceHeader: some View {
        VStack(spacing: 10) {
            Text(model.config.name)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)

            HStack(spacing: 7) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(model.status.title)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(.fill.tertiary, in: Capsule())
            .accessibilityElement(children: .combine)
        }
        .padding(.top, 12)
    }

    private var statusColor: Color {
        switch model.status {
        case .online: return .green
        case .localNetworkDenied: return .orange
        default: return Color(uiColor: .systemGray)
        }
    }

    private var powerControl: some View {
        VStack(spacing: 20) {
            Button {
                model.wake()
            } label: {
                ZStack {
                    Circle()
                        .fill(Color(uiColor: .secondarySystemGroupedBackground))
                    Circle()
                        .strokeBorder(Color(uiColor: .separator), lineWidth: 0.5)
                    if model.isSending {
                        ProgressView()
                            .controlSize(.large)
                    } else {
                        Image(systemName: "power")
                            .font(.system(size: 68, weight: .regular))
                            .foregroundStyle(model.status == .online ? Color.green : Color.accentColor)
                    }
                }
                .frame(width: 184, height: 184)
                .contentShape(Circle())
                .shadow(color: .black.opacity(0.08), radius: 16, x: 0, y: 6)
            }
            .buttonStyle(PowerButtonStyle())
            .disabled(model.isSending)
            .accessibilityLabel("Wake \(model.config.name)")
            .accessibilityHint("Sends a signal over your home network to turn on the PC.")

            VStack(spacing: 8) {
                Text(model.isSending ? "Sending…" : "Tap to wake")
                    .font(.headline)

                if let record = model.lastRecord {
                    VStack(spacing: 4) {
                        Label {
                            Text(record.message)
                                .multilineTextAlignment(.center)
                        } icon: {
                            Image(systemName: record.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(record.succeeded ? Color.green : Color.orange)
                        }
                        .font(.subheadline)
                        .foregroundStyle(record.succeeded ? Color.primary : Color.secondary)

                        Text(record.date.formatted(date: .abbreviated, time: .standard))
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)

                    if let detail = model.detail {
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }

                    if !record.succeeded || model.status == .localNetworkDenied {
                        Button("Open iPhone Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .font(.subheadline)
                    }
                } else {
                    Text("Connect your iPhone to the same network as your PC.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(minHeight: 100, alignment: .top)
        }
    }

    private var deviceDetails: some View {
        VStack(spacing: 10) {
            VStack(spacing: 0) {
                detailRow("MAC Address", value: model.config.macAddress)
                Divider().padding(.leading, 16)
                detailRow("IP Address", value: model.config.ipAddress)
                Divider().padding(.leading, 16)
                detailRow("Broadcast", value: model.config.broadcastAddress)
            }
            .background(
                Color(uiColor: .secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )

            Text("This button only turns on your PC. “No response” can also mean Windows Firewall is blocking the status check.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
        }
    }

    private func detailRow(_ title: String, value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(title)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 12)
                Text(value)
                    .monospaced()
                    .textSelection(.enabled)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .foregroundStyle(.secondary)
                Text(value)
                    .monospaced()
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}

private struct PowerButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.2), value: configuration.isPressed)
    }
}

#Preview {
    ContentView()
}
