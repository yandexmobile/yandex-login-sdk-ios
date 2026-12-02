
enum ApplicationPrimacy: String {
    
    case primary, secondary
    
    static func primacies(for strategy: YandexLoginSDK.AuthorizationStrategy) -> [ApplicationPrimacy]? {
        switch strategy {
        case .webOnly:
            return nil
        case .`default`:
            return [.secondary, .primary]
        case .primaryOnly:
            return [.primary]
        }
    }
    
}
