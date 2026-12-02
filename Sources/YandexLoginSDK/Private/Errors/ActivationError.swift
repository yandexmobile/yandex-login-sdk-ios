
enum ActivationError: YandexLoginSDKError {
    
    case absentURLTypesScheme(scheme: String)
    
    var message: String {
        var message: String
        
        switch self {
        case .absentURLTypesScheme(let scheme):
            message = """
                      Couldn't find URL scheme in URL types. In Info.plist file one of dictionaries in \
                      CFBundleURLTypes array must contain a value for key CFBundleURLSchemes. This value must \
                      be an array containig the scheme.
                      - URL scheme: \(scheme)
                      """
        }
        
        return message
    }
    
}
