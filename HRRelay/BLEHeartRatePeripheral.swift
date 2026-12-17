import Foundation
import CoreBluetooth

/// 以標準 BLE Heart Rate Service 廣播心率，讓 Garmin Edge 當一般心率感測器配對。
/// Service 0x180D，Characteristic 0x2A37（Heart Rate Measurement, notify）。
final class BLEHeartRatePeripheral: NSObject, ObservableObject {
    @Published var bluetoothState: CBManagerState = .unknown
    @Published var isAdvertising = false
    @Published var connectedCentrals = 0

    private var peripheralManager: CBPeripheralManager!
    private var measurementCharacteristic: CBMutableCharacteristic?

    private let serviceUUID = CBUUID(string: "180D")
    private let measurementUUID = CBUUID(string: "2A37")
    private let bodySensorLocationUUID = CBUUID(string: "2A38")

    override init() {
        super.init()
        peripheralManager = CBPeripheralManager(delegate: self, queue: nil)
    }

    var stateDescription: String {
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
        guard peripheralManager.state == .poweredOn else { return }
        setupServiceIfNeeded()
        peripheralManager.startAdvertising([
            CBAdvertisementDataServiceUUIDsKey: [serviceUUID],
            CBAdvertisementDataLocalNameKey: "HR Relay"
        ])
        isAdvertising = true
    }

    func stopAdvertising() {
        peripheralManager.stopAdvertising()
        isAdvertising = false
    }

    /// 送出 Heart Rate Measurement：flags 0x00（uint8 心率、無接觸狀態、無能量/RR 欄位）+ bpm
    func send(heartRate bpm: Int) {
        guard let characteristic = measurementCharacteristic else { return }
        let value = Data([0x00, UInt8(clamping: bpm)])
        peripheralManager.updateValue(value, for: characteristic, onSubscribedCentrals: nil)
    }

    private func setupServiceIfNeeded() {
        guard measurementCharacteristic == nil else { return }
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
        if peripheral.state != .poweredOn {
            isAdvertising = false
            measurementCharacteristic = nil
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        connectedCentrals += 1
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didUnsubscribeFrom characteristic: CBCharacteristic) {
        connectedCentrals = max(0, connectedCentrals - 1)
    }
}
