import Foundation
import CoreBluetooth

/// 以標準 BLE Heart Rate Service 廣播心率，讓 Garmin Edge 當一般心率感測器配對。
/// Service 0x180D，Characteristic 0x2A37（Heart Rate Measurement, notify）。
///
/// 防禦式設計：init 不建立 CBPeripheralManager（建立即觸發藍牙權限檢查，
/// Info.plist 若缺 NSBluetoothAlwaysUsageDescription 會被系統殺掉）。
/// 按下開始後先檢查 usage description 與授權狀態，再建立 manager；
/// 所有錯誤都寫進 errorMessage 顯示在畫面上，不閃退。
final class BLEHeartRatePeripheral: NSObject, ObservableObject {
    @Published var bluetoothState: CBManagerState = .unknown
    @Published var isAdvertising = false
    @Published var connectedCentrals = 0
    @Published var errorMessage: String?

    private var peripheralManager: CBPeripheralManager?
    private var measurementCharacteristic: CBMutableCharacteristic?
    private var wantsAdvertising = false

    private let serviceUUID = CBUUID(string: "180D")
    private let measurementUUID = CBUUID(string: "2A37")
    private let bodySensorLocationUUID = CBUUID(string: "2A38")

    // init 刻意不做任何 CoreBluetooth 呼叫。
    override init() {
        super.init()
    }

    var stateDescription: String {
        guard peripheralManager != nil else { return "藍牙尚未啟動" }
        switch bluetoothState {
        case .poweredOn: return "藍牙已開啟"
        case .poweredOff: return "藍牙已關閉，請開啟藍牙"
        case .unauthorized: return "未授權使用藍牙，請到設定開啟"
        case .unsupported: return "此裝置不支援藍牙 LE"
        case .resetting: return "藍牙重置中…"
        default: return "藍牙狀態未知"
        }
    }

    func startAdvertising() {
        errorMessage = nil
        if Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") == nil {
            errorMessage = "Info.plist 缺少 NSBluetoothAlwaysUsageDescription（可能在重簽時遺失），已停止呼叫藍牙以避免閃退。"
            return
        }
        switch CBManager.authorization {
        case .denied, .restricted:
            errorMessage = "藍牙權限被拒絕或受限制，請到「設定 → 隱私權與安全性 → 藍牙」開啟 HR Relay。"
            return
        default:
            break
        }
        wantsAdvertising = true
        if peripheralManager == nil {
            // 建立 manager 會觸發系統藍牙授權提示；狀態變化在 delegate 處理，
            // poweredOn 後才真正開始廣播。
            peripheralManager = CBPeripheralManager(delegate: self, queue: nil)
        } else {
            beginAdvertisingIfReady()
        }
    }

    func stopAdvertising() {
        wantsAdvertising = false
        peripheralManager?.stopAdvertising()
        isAdvertising = false
    }

    /// 送出 Heart Rate Measurement：flags 0x00（uint8 心率、無接觸狀態、無能量/RR 欄位）+ bpm
    func send(heartRate bpm: Int) {
        guard let peripheralManager, let characteristic = measurementCharacteristic else { return }
        let value = Data([0x00, UInt8(clamping: bpm)])
        peripheralManager.updateValue(value, for: characteristic, onSubscribedCentrals: nil)
    }

    private func beginAdvertisingIfReady() {
        guard wantsAdvertising, let peripheralManager else { return }
        guard peripheralManager.state == .poweredOn else {
            if peripheralManager.state == .unauthorized {
                errorMessage = "未授權使用藍牙，請到「設定 → 隱私權與安全性 → 藍牙」開啟 HR Relay。"
            } else if peripheralManager.state == .poweredOff {
                errorMessage = "藍牙已關閉，請開啟藍牙後再按開始。"
            } else if peripheralManager.state == .unsupported {
                errorMessage = "此裝置不支援藍牙 LE。"
            }
            return
        }
        setupServiceIfNeeded()
        peripheralManager.startAdvertising([
            CBAdvertisementDataServiceUUIDsKey: [serviceUUID],
            CBAdvertisementDataLocalNameKey: "HR Relay"
        ])
        // isAdvertising 在 didStartAdvertising delegate 確認後才設 true。
    }

    private func setupServiceIfNeeded() {
        guard let peripheralManager, measurementCharacteristic == nil else { return }
        let measurement = CBMutableCharacteristic(
            type: measurementUUID,
            properties: [.notify],
            value: nil,
            permissions: [.readable]
        )
        // Body Sensor Location：0x01 = Chest（多數碼表不檢查，給個合理值）
        let location = CBMutableCharacteristic(
            type: bodySensorLocationUUID,
            properties: [.read],
            value: Data([0x01]),
            permissions: [.readable]
        )
        let service = CBMutableService(type: serviceUUID, primary: true)
        service.characteristics = [measurement, location]
        peripheralManager.add(service)
        measurementCharacteristic = measurement
    }
}

extension BLEHeartRatePeripheral: CBPeripheralManagerDelegate {
    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        bluetoothState = peripheral.state
        if peripheral.state == .poweredOn {
            beginAdvertisingIfReady()
        } else {
            isAdvertising = false
            measurementCharacteristic = nil
            if wantsAdvertising {
                beginAdvertisingIfReady() // 產生對應的錯誤訊息顯示
            }
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        if let error {
            errorMessage = "加入藍牙心率服務失敗：\(error.localizedDescription)"
        }
    }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        if let error {
            isAdvertising = false
            errorMessage = "開始藍牙廣播失敗：\(error.localizedDescription)"
        } else {
            isAdvertising = true
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        connectedCentrals += 1
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        connectedCentrals = max(0, connectedCentrals - 1)
    }
}
