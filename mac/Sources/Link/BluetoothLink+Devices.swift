import Foundation
import IOBluetooth

// The Mac's Bluetooth controller and the devices paired with it. None of this needs a connection.

extension BluetoothLink {

    func localControllerAddress() -> String {
        IOBluetoothHostController.default()?.addressAsString() ?? "Unknown"
    }

    /// The paired devices by name, the ones with an open Bluetooth connection first.
    func pairedDevices() -> [PairedDeviceInfo] {
        guard let devices = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else { return [] }
        return devices.compactMap { device in
            guard let address = device.addressString else { return nil }
            return PairedDeviceInfo(address: address, name: device.nameOrAddress ?? address,
                                    isConnected: device.isConnected())
        }.sorted { first, second in
            if first.isConnected != second.isConnected { return first.isConnected }
            return first.name.localizedCaseInsensitiveCompare(second.name) == .orderedAscending
        }
    }

    func device(forAddress address: String) -> IOBluetoothDevice? {
        IOBluetoothDevice(addressString: address)
    }

    /// true = the phone can route calls to a headset: macOS has seen its Hands-Free Audio Gateway.
    func supportsHandsFreeAudioGateway(address: String) -> Bool {
        let audioGateway = IOBluetoothSDPUUID(uuid16: 0x111F) // number assigned by the Bluetooth SIG
        return device(forAddress: address)?.getServiceRecord(for: audioGateway) != nil
    }
}
