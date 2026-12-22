
struct AuthorizationParameters {
    
    let clientID: String
    let state: String
    let codeChallenge: String?
    let customValues: String?
    let deviceID: String?
    let deviceName: String?
    let useAccountSelection: Bool
    
    var asDictionary: [String: String] {
        var queryParameters = [
            "client_id": self.clientID,
            "state": self.state,
        ]
        
        if let codeChallenge {
            queryParameters["code_challenge"] = codeChallenge
            queryParameters["code_challenge_method"] = "S256"
        }
        
        if let customValues {
            queryParameters["custom_values"] = customValues
        }

        if let deviceID {
            queryParameters["device_id"] = deviceID
        }

        if let deviceName {
            queryParameters["device_name"] = deviceName
        }
        
        return queryParameters
    }
    
}
