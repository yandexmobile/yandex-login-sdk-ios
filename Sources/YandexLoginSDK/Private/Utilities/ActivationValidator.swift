
import Foundation

enum ActivationValidator {
    
    static func validateActivation(with clientID: String) throws {
        let redirectDeepLinkURLScheme = URLUtilities.urlSchemeDefinedBySDK(forAppWith: clientID)
        if self.infoDictionaryContainsURLTypesScheme(redirectDeepLinkURLScheme) == false {
            throw ActivationError.absentURLTypesScheme(scheme: redirectDeepLinkURLScheme)
        }
    }
    
    private static func infoDictionaryContainsURLTypesScheme(_ scheme: String) -> Bool {
        guard let infoDictionary = Bundle.main.infoDictionary,
              let urlTypes = infoDictionary["CFBundleURLTypes"] as? [[String: Any]]
        else { return false }
        
        for urlType in urlTypes {
            guard let urlSchemes = urlType["CFBundleURLSchemes"] as? [String] else { continue }
                
            if urlSchemes.contains(scheme) { return true }
        }
        
        return false
    }
    
}
