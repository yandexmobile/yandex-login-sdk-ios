
import UIKit
import YandexLoginSDK

enum ClientIDs: String {
    case defaultId = "57a8133c69d947388a67164dfdbc46d3"
    case withChildId = "3e20d6a92fa34a73a4b65838ef047c54"
    case testId = "e59824a58e2f440aa358f2b3eb13e364"
}

let savedClientIdKey : String = "SavedClientIDKey"

func clientNumFromId(cliendId: String) -> Int {
    if cliendId == ClientIDs.defaultId.rawValue {
        return 0
    } else if cliendId == ClientIDs.withChildId.rawValue {
        return 1
    } else if cliendId == ClientIDs.testId.rawValue {
        return 2
    }
    return 0
}

func clientIdFromNum(clientIndex: Int) -> String {
    if clientIndex == 0 {
        return ClientIDs.defaultId.rawValue
    } else if clientIndex == 1 {
        return ClientIDs.withChildId.rawValue
    } else if clientIndex == 2 {
        return ClientIDs.testId.rawValue
    }
    return ClientIDs.defaultId.rawValue
}

final class ViewController: UIViewController {
    
    @IBOutlet weak var segmentedControl: UISegmentedControl!
    @IBOutlet weak var clientIDSelector: UISegmentedControl!
    @IBOutlet weak var webViewSwitch: UISwitch!
    @IBOutlet weak var tableView: UITableView!
    @IBOutlet weak var logoutButton: UIButton!
    @IBOutlet weak var logoutWithChildButton: UIButton!

    private var customValues: [String: String] = [:]
    private var customValuesAsArray: [(key: String, value: String)] = []
    private let deviceSettings: DeviceSettingsViewController = {
        if #available(iOS 13.0, *) {
            return DeviceSettingsViewController(style: .insetGrouped)
        }
        return DeviceSettingsViewController(style: .grouped)
    }()
    private var authorizationSource: YandexLoginSDK.AuthorizationStrategy = .default
    private var loginResult: LoginResult? {
        didSet {
            logoutButton.isEnabled = (loginResult != nil)
        }
    }
    private var loginWithChildResult: LoginResult? {
        didSet {
            logoutWithChildButton.isEnabled = (loginWithChildResult != nil)
        }
    }
    private var didStartWithCustomID = false
    private let useWebViewKey = "UseWKWebView"
    private var webAuthorizationMethod: YandexLoginSDK.WebAuthorizationMethod {
        self.webViewSwitch.isOn ? .webView : .system
    }

    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()
    
    private var customValuesURL: URL? {
        guard let cachesURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        else { return nil }
        
        let customValuesURL: URL
        if #available(iOS 16.0, *) {
            customValuesURL = cachesURL.appending(path: "CustomValues.json")
        } else {
            customValuesURL = cachesURL.appendingPathComponent("CustomValues.json")
        }
        
        return customValuesURL
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        self.title = "Yandex LoginSDK \(YandexLoginSDK.version)"
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "Settings", style: .plain, target: self, action: #selector(showDeviceSettings)
        )
        self.webViewSwitch.isOn = UserDefaults.standard.bool(forKey: self.useWebViewKey)
        self.loadCustomValues()
        self.customValuesAsArray = self.customValues.map { ($0, $1) }
        
        self.tableView.delegate = self
        self.tableView.dataSource = self
        self.tableView.register(CustomValuesCell.self, forCellReuseIdentifier: CustomValuesCell.reuseIdentfier)
        
        YandexLoginSDK.shared.add(observer: self)
        
        self.clientIDSelector.selectedSegmentIndex = UserDefaults.standard.integer(forKey: savedClientIdKey)
    }
    
    private func loadCustomValues() {
        do {
            guard let customValuesURL = self.customValuesURL else { return }
            guard FileManager.default.fileExists(atPath: customValuesURL.absoluteString) else { return }
            
            let data = try Data(contentsOf: customValuesURL)
            self.customValues = try decoder.decode(Dictionary<String, String>.self, from: data)
        } catch {
            self.errorOccured(error)
        }
    }
    
    private func saveCustomValues() {
        do {
            guard let customValuesURL = self.customValuesURL else { return }
            
            let data = try encoder.encode(self.customValues)
            try data.write(to: customValuesURL)
        } catch {
            self.errorOccured(error)
        }
    }
    
    @IBAction func webViewSwitchChanged(_ sender: UISwitch) {
        UserDefaults.standard.set(sender.isOn, forKey: self.useWebViewKey)
    }

    @objc private func showDeviceSettings() {
        self.navigationController?.pushViewController(self.deviceSettings, animated: true)
    }

    @IBAction func loginButtonPressed(_ sender: UIButton) {
        do {
            let authorizationStrategy: YandexLoginSDK.AuthorizationStrategy
            switch self.segmentedControl.selectedSegmentIndex {
            case 0:
                authorizationStrategy = .default
            case 1:
                authorizationStrategy = .webOnly
            case 2:
                authorizationStrategy = .primaryOnly
            default:
                fatalError("Segmented control is configured to only have 2 segments.")
            }

            didStartWithCustomID = false
            if self.deviceSettings.freshLogin {
                try YandexLoginSDK.shared.logout()
                self.loginResult = nil
                if clientIdFromNum(clientIndex: self.clientIDSelector.selectedSegmentIndex) == ClientIDs.withChildId.rawValue {
                    self.loginWithChildResult = nil
                }
            }
            try YandexLoginSDK.shared.authorize(
                with: self,
                customValues: self.customValues.isEmpty ? nil : self.customValues,
                deviceID: self.deviceSettings.deviceID,
                deviceName: self.deviceSettings.deviceName,
                useAccountSelection: self.deviceSettings.useAccountSelection,
                authorizationStrategy: authorizationStrategy,
                webAuthorizationMethod: self.webAuthorizationMethod
            )
        } catch {
            self.errorOccured(error)
        }
    }

    @IBAction func loginWithChildButtonPressed(_ sender: UIButton) {
        do {
            let authorizationStrategy: YandexLoginSDK.AuthorizationStrategy
            switch self.segmentedControl.selectedSegmentIndex {
            case 0:
                authorizationStrategy = .default
            case 1:
                authorizationStrategy = .webOnly
            case 2:
                authorizationStrategy = .primaryOnly
            default:
                fatalError("Segmented control is configured to only have 2 segments.")
            }

            didStartWithCustomID = true
            if self.deviceSettings.freshLogin {
                try YandexLoginSDK.shared.logout(with: ClientIDs.withChildId.rawValue)
                if clientIdFromNum(clientIndex: self.clientIDSelector.selectedSegmentIndex) == ClientIDs.withChildId.rawValue {
                    self.loginResult = nil
                }
                self.loginWithChildResult = nil
            }
            try YandexLoginSDK.shared.authorize(
                with: ClientIDs.withChildId.rawValue,
                parentViewController: self,
                customValues: self.customValues.isEmpty ? nil : self.customValues,
                deviceID: self.deviceSettings.deviceID,
                deviceName: self.deviceSettings.deviceName,
                useAccountSelection: self.deviceSettings.useAccountSelection,
                authorizationStrategy: authorizationStrategy,
                webAuthorizationMethod: self.webAuthorizationMethod
            )
        } catch {
            self.errorOccured(error)
        }
    }

    @IBAction func logoutButtonPressed(_ sender: UIButton) {
        do {
            try YandexLoginSDK.shared.logout()
            self.loginResult = nil
        } catch {
            self.errorOccured(error)
        }
    }

    @IBAction func logoutWithChildButtonPressed(_ sender: UIButton) {
        do {
            try YandexLoginSDK.shared.logout(with: ClientIDs.withChildId.rawValue)
            self.loginWithChildResult = nil
        } catch {
            self.errorOccured(error)
        }
    }

    @IBAction func infoButtonPressed(_ sender: UIBarButtonItem) {
        let alertController: UIAlertController
        
        if let loginResult = self.loginResult {
            alertController = UIAlertController(
                title: "Login Result",
                message: loginResult.asString,
                preferredStyle: .alert
            )
            
            let copyAction = UIAlertAction(title: "Copy and Close", style: .default) { _ in
                UIPasteboard.general.string = loginResult.asString
            }
            alertController.addAction(copyAction)
        } else {
            alertController = UIAlertController(
                title: "Login Result",
                message: "There is no login result.",
                preferredStyle: .alert
            )
        }
        
        let cancelAction = UIAlertAction(title: "Cancel", style: .cancel)
        alertController.addAction(cancelAction)
        
        self.present(alertController, animated: true)
    }
    
    @IBAction func plusButtonPressed(_ sender: UIButton) {
        let alertController = UIAlertController(title: "Add New Custom Value", message: nil, preferredStyle: .alert)
        
        let addAction = UIAlertAction(title: "OK", style: .default) { _ in
            guard let key = alertController.textFields?[0].text,
                  self.customValues[key] == nil,
                  let value = alertController.textFields?[1].text
            else { return }
            
            self.customValues[key] = value
            self.customValuesAsArray.append((key, value))
            self.tableView.reloadData()
            self.saveCustomValues()
        }
        
        let cancelAction = UIAlertAction(title: "Cancel", style: .cancel)
        
        alertController.addTextField { textField in
            textField.placeholder = "key"
        }
        
        alertController.addTextField { textField in
            textField.placeholder = "value"
        }
        
        alertController.addAction(addAction)
        alertController.addAction(cancelAction)
        
        self.present(alertController, animated: true)
    }
    
    @IBAction func eraseButtonPressed(_ sender: UIButton) {
        var totalValues: Double = 0
        for _ in self.customValuesAsArray {
            Timer.scheduledTimer(withTimeInterval: 0.15 * totalValues, repeats: false) { _ in
                let (key, _) = self.customValuesAsArray.removeFirst()
                self.customValues.removeValue(forKey: key)
                self.tableView.deleteRows(at: [IndexPath(row: 0, section: 0)], with: .automatic)
                self.saveCustomValues()
            }
            totalValues += 1
        }
    }
    
    @IBAction func cliendIDSwitchChanged(_ sender: UISegmentedControl) {
        UserDefaults.standard.set(sender.selectedSegmentIndex, forKey: savedClientIdKey)
        let clientId = clientIdFromNum(clientIndex: sender.selectedSegmentIndex)
        do {
            try YandexLoginSDK.shared.activate(with: clientId)
        } catch {
            UIApplication.shared.keyWindow?.rootViewController?.errorOccured(error)
        }
    }
    
}

private final class DeviceSettingsViewController: UITableViewController {
    private var sendDeviceID = false
    private var sendDeviceName = false
    private var deviceIDValue = ""
    private var deviceNameValue = ""
    private(set) var freshLogin = false
    private(set) var useAccountSelection = false

    var deviceID: String? { sendDeviceID ? deviceIDValue : nil }
    var deviceName: String? { sendDeviceName ? deviceNameValue : nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Authorization settings"
        tableView.accessibilityIdentifier = "deviceSettings"
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 3 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        2
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        ["Device ID", "Device name", "Login"][section]
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch section {
        case 0:
            return "Off: device_id is omitted. On: the value is sent, including an empty string."
        case 1:
            return "Off: web login uses the system device name; app login omits device_name. On: the value overrides the name. Settings apply to both Login buttons and are kept only while the sample is running."
        default:
            return "Fresh login clears the selected client's saved SDK login before each attempt. This does not sign out of the browser or Yandex app. Enable it to avoid a cached result when testing account selection. Account selection requests automatic account selection in a supporting Yandex app; it does not apply to web login. Both settings apply to both Login buttons and reset when the sample restarts."
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        if indexPath.row == 0 || indexPath.section == 2 {
            let toggle = UISwitch()
            switch indexPath.section {
            case 0:
                cell.textLabel?.text = "Send device_id"
                toggle.isOn = sendDeviceID
                toggle.accessibilityIdentifier = "sendDeviceID"
                toggle.addTarget(self, action: #selector(deviceIDSwitchChanged(_:)), for: .valueChanged)
            case 1:
                cell.textLabel?.text = "Send device_name"
                toggle.isOn = sendDeviceName
                toggle.accessibilityIdentifier = "sendDeviceName"
                toggle.addTarget(self, action: #selector(deviceNameSwitchChanged(_:)), for: .valueChanged)
            case 2 where indexPath.row == 0:
                cell.textLabel?.text = "Fresh login"
                toggle.isOn = freshLogin
                toggle.accessibilityIdentifier = "freshLogin"
                toggle.addTarget(self, action: #selector(freshLoginSwitchChanged(_:)), for: .valueChanged)
            default:
                cell.textLabel?.text = "Account selection"
                toggle.isOn = self.useAccountSelection
                toggle.accessibilityIdentifier = "useAccountSelection"
                toggle.addTarget(self, action: #selector(accountSelectionSwitchChanged(_:)), for: .valueChanged)
            }
            toggle.accessibilityLabel = cell.textLabel?.text
            cell.accessoryView = toggle
            cell.selectionStyle = .none
        } else {
            let value = indexPath.section == 0 ? deviceIDValue : deviceNameValue
            cell.textLabel?.text = "Value"
            cell.detailTextLabel?.text = value.isEmpty ? "Empty string (\"\")" : value
            cell.detailTextLabel?.numberOfLines = 0
            cell.accessoryType = .disclosureIndicator
            cell.accessibilityIdentifier = indexPath.section == 0 ? "deviceIDValue" : "deviceNameValue"
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section < 2, indexPath.row == 1 else { return }
        let isDeviceID = indexPath.section == 0
        let alert = UIAlertController(
            title: isDeviceID ? "device_id" : "device_name",
            message: "Enter the value as plain text. Leave blank to test an empty string. Enable Send to include it in the next login.",
            preferredStyle: .alert
        )
        alert.addTextField { field in
            field.text = isDeviceID ? self.deviceIDValue : self.deviceNameValue
            field.placeholder = isDeviceID ? "app-device-id" : "My iPhone"
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.spellCheckingType = .no
            field.smartQuotesType = .no
            field.smartDashesType = .no
            field.clearButtonMode = .whileEditing
            field.accessibilityIdentifier = "deviceParameterValue"
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Save", style: .default) { [weak self, weak alert] _ in
            guard let self, let value = alert?.textFields?.first?.text else { return }
            if isDeviceID {
                self.deviceIDValue = value
            } else {
                self.deviceNameValue = value
            }
            self.tableView.reloadRows(at: [indexPath], with: .none)
        })
        present(alert, animated: true)
    }

    @objc private func deviceIDSwitchChanged(_ sender: UISwitch) { sendDeviceID = sender.isOn }
    @objc private func deviceNameSwitchChanged(_ sender: UISwitch) { sendDeviceName = sender.isOn }
    @objc private func freshLoginSwitchChanged(_ sender: UISwitch) { freshLogin = sender.isOn }
    @objc private func accountSelectionSwitchChanged(_ sender: UISwitch) { self.useAccountSelection = sender.isOn }
}

extension ViewController: UITableViewDelegate {
    
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
    }
    
}

extension ViewController: UITableViewDataSource {
    
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return self.customValuesAsArray.count
    }
    
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: CustomValuesCell.reuseIdentfier, for: indexPath)
        guard let customValuesCell = cell as? CustomValuesCell else { return cell }
        customValuesCell.key = self.customValuesAsArray[indexPath.row].key
        customValuesCell.value = self.customValuesAsArray[indexPath.row].value
        return customValuesCell
    }
    
    func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool { true }
    
    func tableView(
        _ tableView: UITableView,
        commit editingStyle: UITableViewCell.EditingStyle,
        forRowAt indexPath: IndexPath
    ) {
        switch editingStyle {
        case .delete:
            let key = self.customValuesAsArray[indexPath.row].key
            self.customValuesAsArray.remove(at: indexPath.row)
            self.customValues.removeValue(forKey: key)
            self.tableView.deleteRows(at: [indexPath], with: .automatic)
            self.saveCustomValues()
        default:
            break
        }
    }
    
}

extension ViewController: YandexLoginSDKObserver {
    
    func didFinishLogin(with result: Result<LoginResult, Error>) {
        switch result {
        case .success(let loginResult):
            if didStartWithCustomID {
                self.loginWithChildResult = loginResult
            } else {
                self.loginResult = loginResult
            }
        case .failure(let error):
            self.errorOccured(error)
        }
    }
    
}
