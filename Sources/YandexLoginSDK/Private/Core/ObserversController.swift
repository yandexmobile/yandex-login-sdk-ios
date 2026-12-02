
import Foundation

final class ObserversController {
    
    private let synchronizationQueue = DispatchQueue(
        label: "ru.yandex.login-sdk.observers-controller.synchronization-queue.\(UUID().uuidString)"
    )
    
    private var observers: [any YandexLoginSDKObserver] = []
    
    func add(_ observer: any YandexLoginSDKObserver) {
        synchronizationQueue.sync {
            observers.append(observer)
        }
    }
    
    func remove(_ observer: any YandexLoginSDKObserver) {
        synchronizationQueue.sync {
            observers.removeAll { $0 === observer }
        }
    }
    
    func notifyLoginDidFinish(with result: Result<LoginResult, any Error>) {
        let observers = synchronizationQueue.sync { self.observers }
        observers.forEach { $0.didFinishLogin(with: result) }
    }
    
}
