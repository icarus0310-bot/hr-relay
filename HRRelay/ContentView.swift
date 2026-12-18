import SwiftUI
import HealthKit

struct ContentView: View {
    @StateObject private var heartRateManager = HeartRateManager()
    @StateObject private var peripheral = BLEHeartRatePeripheral()
    @State private var isRunning = false

    // 啟動診斷：只讀 Bundle 資訊與可用性旗標，不呼叫任何可能閃退的 API。
    private var diagnostics: [String] {
        let healthDesc = Bundle.main.object(forInfoDictionaryKey: "NSHealthShareUsageDescription") != nil
        let btDesc = Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") != nil
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return [
            "版本 \(version) (\(build))",
            "HealthKit 可用：\(HKHealthStore.isHealthDataAvailable() ? "是" : "否")",
            "NSHealthShareUsageDescription：\(healthDesc ? "有" : "缺少")",
            "NSBluetoothAlwaysUsageDescription：\(btDesc ? "有" : "缺少")",
        ]
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Text("HR Relay")
                    .font(.largeTitle.bold())

                VStack(spacing: 4) {
                    Text(heartRateManager.heartRate.map { "\($0)" } ?? "--")
                        .font(.system(size: 96, weight: .bold, design: .rounded))
                    Text("bpm")
                        .foregroundStyle(.secondary)
                    if let lastUpdate = heartRateManager.lastUpdate {
                        Text("最後更新 \(lastUpdate.formatted(date: .omitted, time: .standard))")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Label(heartRateManager.statusMessage, systemImage: "heart")
                    Label(peripheral.stateDescription, systemImage: "antenna.radiowaves.left.and.right")
                    Label(peripheral.isAdvertising ? "廣播中（HR Relay）" : "未廣播",
                          systemImage: peripheral.isAdvertising ? "dot.radiowaves.left.and.right" : "circle")
                    Label("已連線裝置：\(peripheral.connectedCentrals)", systemImage: "link")
                    if let error = heartRateManager.errorMessage {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                    if let error = peripheral.errorMessage {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    isRunning.toggle()
                    if isRunning {
                        heartRateManager.onHeartRate = { bpm in
                            peripheral.send(heartRate: bpm)
                        }
                        heartRateManager.start()
                        peripheral.startAdvertising()
                    } else {
                        heartRateManager.stop()
                        peripheral.stopAdvertising()
                    }
                } label: {
                    Text(isRunning ? "停止廣播" : "開始廣播")
                        .font(.title3.bold())
                        .frame(maxWidth: .infinity)
                        .padding()
                }
                .buttonStyle(.borderedProminent)
                .tint(isRunning ? .red : .green)

                VStack(alignment: .leading, spacing: 4) {
                    Text("診斷資訊")
                        .font(.footnote.bold())
                        .foregroundStyle(.secondary)
                    ForEach(diagnostics, id: \.self) { line in
                        Text(line)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text("使用前請先在 Apple Watch 或 AirPods Pro 3 開始運動記錄，心率才會寫入 Apple Health。Garmin 配對前請先完全關閉 Garmin Connect。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding()
        }
    }
}

#Preview {
    ContentView()
}
