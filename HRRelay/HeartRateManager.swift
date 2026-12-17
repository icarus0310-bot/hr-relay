import Foundation
import HealthKit

/// 從 Apple Health 讀取即時心率（Apple Watch / AirPods Pro 3 寫入的 heartRate 樣本）。
/// 使用 HKAnchoredObjectQuery 串流新樣本；另以 HKObserverQuery + 背景傳遞確保 App 在背景時也能收到更新。
final class HeartRateManager: ObservableObject {
    @Published var heartRate: Int?
    @Published var lastUpdate: Date?
    @Published var authorized = false
    @Published var errorMessage: String?

    private let store = HKHealthStore()
    private let heartRateType = HKQuantityType.quantityType(forIdentifier: .heartRate)!
    private var anchoredQuery: HKAnchoredObjectQuery?
    private var observerQuery: HKObserverQuery?

    /// 每次收到新心率時呼叫（主執行緒）。
    var onHeartRate: ((Int) -> Void)?

    func requestAuthorization() {
        guard HKHealthStore.isHealthDataAvailable() else {
            errorMessage = "此裝置不支援 HealthKit"
            return
        }
        store.requestAuthorization(toShare: nil, read: [heartRateType]) { [weak self] success, error in
            DispatchQueue.main.async {
                self?.authorized = success
                if let error {
                    self?.errorMessage = "HealthKit 授權失敗：\(error.localizedDescription)"
                }
            }
        }
    }

    func start() {
        requestAuthorization()
        startAnchoredQuery()
        startObserverQuery()
        // 背景傳遞：App 被系統喚醒時也能收到新心率通知
        store.enableBackgroundDelivery(for: heartRateType, frequency: .immediate) { _, _ in }
    }

    func stop() {
        if let anchoredQuery { store.stop(anchoredQuery) }
        if let observerQuery { store.stop(observerQuery) }
        anchoredQuery = nil
        observerQuery = nil
        store.disableBackgroundDelivery(for: heartRateType) { _, _ in }
    }

    private func startAnchoredQuery() {
        // 只取最近 5 分鐘內的樣本作為起點，之後串流新樣本
        let predicate = HKQuery.predicateForSamples(
            withStart: Date().addingTimeInterval(-300),
            end: nil,
            options: .strictStartDate
        )
        let query = HKAnchoredObjectQuery(
            type: heartRateType,
            predicate: predicate,
            anchor: nil,
            limit: HKObjectQueryNoLimit
        ) { [weak self] _, samples, _, _, _ in
            self?.handle(samples: samples)
        }
        query.updateHandler = { [weak self] _, samples, _, _, _ in
            self?.handle(samples: samples)
        }
        anchoredQuery = query
        store.execute(query)
    }

    private func startObserverQuery() {
        let query = HKObserverQuery(sampleType: heartRateType, predicate: nil) { [weak self] _, completion, error in
            if error == nil {
                self?.fetchLatest()
            }
            completion()
        }
        observerQuery = query
        store.execute(query)
    }

    private func fetchLatest() {
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
        let query = HKSampleQuery(
            sampleType: heartRateType,
            predicate: nil,
            limit: 1,
            sortDescriptors: [sort]
        ) { [weak self] _, samples, _ in
            self?.handle(samples: samples)
        }
        store.execute(query)
    }

    private func handle(samples: [HKSample]?) {
        guard let samples = samples as? [HKQuantitySample],
              let latest = samples.max(by: { $0.endDate < $1.endDate }) else { return }
        let bpm = Int(latest.quantity.doubleValue(for: HKUnit.count().unitDivided(by: .minute())).rounded())
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.heartRate = bpm
            self.lastUpdate = latest.endDate
            self.onHeartRate?(bpm)
        }
    }
}
