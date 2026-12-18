import Foundation
import HealthKit

/// 從 Apple Health 讀取即時心率（Apple Watch / AirPods Pro 3 寫入的 heartRate 樣本）。
///
/// 防禦式設計（免費簽名 / Sideloadly 重簽情境）：
/// - init 完全不碰 HealthKit，避免啟動即閃退。
/// - 按下開始後才建立 HKHealthStore，先檢查 isHealthDataAvailable 與 Info.plist
///   的 NSHealthShareUsageDescription 是否存在（重簽遺失時呼叫 HealthKit 會被系統殺掉）。
/// - 授權完成且無錯誤才啟動查詢；任何錯誤都寫進 errorMessage 顯示在畫面上，不閃退。
final class HeartRateManager: ObservableObject {
    @Published var heartRate: Int?
    @Published var lastUpdate: Date?
    @Published var authorized = false
    @Published var statusMessage: String = "尚未啟動"
    @Published var errorMessage: String?

    private var store: HKHealthStore?
    private var heartRateType: HKQuantityType?
    private var anchoredQuery: HKAnchoredObjectQuery?
    private var observerQuery: HKObserverQuery?
    private var isRunning = false

    /// 每次收到新心率時呼叫（主執行緒）。
    var onHeartRate: ((Int) -> Void)?

    // init 刻意不做任何 HealthKit 呼叫。
    init() {}

    /// 啟動前檢查，回傳問題描述；nil 表示可以繼續。
    private func preflightProblem() -> String? {
        if Bundle.main.object(forInfoDictionaryKey: "NSHealthShareUsageDescription") == nil {
            return "Info.plist 缺少 NSHealthShareUsageDescription（可能在重簽時遺失），已停止呼叫 HealthKit 以避免閃退。"
        }
        guard HKHealthStore.isHealthDataAvailable() else {
            return "此裝置不支援 HealthKit（isHealthDataAvailable = false）。"
        }
        return nil
    }

    func start() {
        guard !isRunning else { return }
        errorMessage = nil

        if let problem = preflightProblem() {
            errorMessage = problem
            statusMessage = "HealthKit 無法啟動"
            return
        }
        guard let type = HKQuantityType.quantityType(forIdentifier: .heartRate) else {
            errorMessage = "無法取得 heartRate 資料類型。"
            statusMessage = "HealthKit 無法啟動"
            return
        }

        let store = HKHealthStore()
        self.store = store
        self.heartRateType = type
        isRunning = true
        statusMessage = "正在請求 HealthKit 授權…"

        store.requestAuthorization(toShare: nil, read: [type]) { [weak self] success, error in
            DispatchQueue.main.async {
                guard let self, self.isRunning else { return }
                if let error {
                    // 常見原因：免費簽名剝除了 HealthKit entitlement。
                    self.authorized = false
                    self.errorMessage = "HealthKit 授權失敗：\(error.localizedDescription)（免費簽名可能已剝除 HealthKit entitlement）"
                    self.statusMessage = "HealthKit 授權失敗"
                    self.isRunning = false
                    return
                }
                guard success else {
                    self.authorized = false
                    self.errorMessage = "HealthKit 授權未通過（success = false）。"
                    self.statusMessage = "HealthKit 授權未通過"
                    self.isRunning = false
                    return
                }
                self.authorized = true
                self.statusMessage = "HealthKit 已授權，讀取心率中"
                self.startAnchoredQuery()
                self.startObserverQuery()
                // 背景傳遞失敗不致命（免費簽名常無此 entitlement），只記錄不中斷。
                store.enableBackgroundDelivery(for: type, frequency: .immediate) { _, bgError in
                    if let bgError {
                        DispatchQueue.main.async { [weak self] in
                            self?.statusMessage = "HealthKit 已授權（背景傳遞不可用：\(bgError.localizedDescription)）"
                        }
                    }
                }
            }
        }
    }

    func stop() {
        isRunning = false
        if let store {
            if let anchoredQuery { store.stop(anchoredQuery) }
            if let observerQuery { store.stop(observerQuery) }
            if let heartRateType {
                store.disableBackgroundDelivery(for: heartRateType) { _, _ in }
            }
        }
        anchoredQuery = nil
        observerQuery = nil
        statusMessage = "已停止"
    }

    private func startAnchoredQuery() {
        guard let store, let heartRateType else { return }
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
        ) { [weak self] _, samples, _, _, error in
            self?.handle(samples: samples, error: error)
        }
        query.updateHandler = { [weak self] _, samples, _, _, error in
            self?.handle(samples: samples, error: error)
        }
        anchoredQuery = query
        store.execute(query)
    }

    private func startObserverQuery() {
        guard let store, let heartRateType else { return }
        let query = HKObserverQuery(sampleType: heartRateType, predicate: nil) { [weak self] _, completion, error in
            if let error {
                DispatchQueue.main.async { [weak self] in
                    self?.errorMessage = "HealthKit 觀察查詢錯誤：\(error.localizedDescription)"
                }
            } else {
                self?.fetchLatest()
            }
            completion()
        }
        observerQuery = query
        store.execute(query)
    }

    private func fetchLatest() {
        guard let store, let heartRateType else { return }
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
        let query = HKSampleQuery(
            sampleType: heartRateType,
            predicate: nil,
            limit: 1,
            sortDescriptors: [sort]
        ) { [weak self] _, samples, error in
            self?.handle(samples: samples, error: error)
        }
        store.execute(query)
    }

    private func handle(samples: [HKSample]?, error: Error?) {
        if let error {
            DispatchQueue.main.async { [weak self] in
                self?.errorMessage = "讀取心率失敗：\(error.localizedDescription)"
            }
            return
        }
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
