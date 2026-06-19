#if !os(visionOS)
import Foundation
import UIKit

extension iPadTableTennisHostModel {
    func startPhoneBrowsing() {
        if phoneClient == nil {
            let client = BouncyPaddleClient(receiverRole: .ipadReceiver, deviceName: UIDevice.current.name)
            client.onStateChange = { [weak self] status in
                DispatchQueue.main.async {
                    self?.controllerStatus = status
                    switch status {
                    case .connected:
                        self?.controllerWarning = nil
                        self?.sendLatencyProbe()
                    case .waiting(let reason), .failed(let reason):
                        self?.controllerWarning = Self.shortNetworkReason(reason)
                    default:
                        break
                    }
                }
            }
            client.onWarning = { [weak self] reason in
                DispatchQueue.main.async {
                    self?.controllerWarning = Self.shortNetworkReason(reason)
                }
            }
            client.onMessage = { [weak self] message in
                DispatchQueue.main.async {
                    self?.handlePhoneMessage(message)
                }
            }
            phoneClient = client
        }

        controllerStatus = .browsing
        controllerWarning = nil
        phoneClient?.startBrowsing()
    }

    func disconnectPhone() {
        phoneClient?.send(.controllerEvent(.disconnect))
        phoneClient?.disconnect()
        phoneClient = nil
        latestPhoneSample = nil
        controllerStatus = .disconnected
        controllerSampleAgeMilliseconds = nil
        controllerCalibrated = false
        controllerWarning = nil
    }
}
#endif
