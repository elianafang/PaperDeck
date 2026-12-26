import Foundation

@objc(PaperDeckDeviceKeyAPI) protocol DeviceKeyAPI {
    func request(_ operation: String, item: String, reply: @escaping (Data?) -> Void)
}
