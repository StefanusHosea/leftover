import Foundation

let leftoverHelperMachName = "id.hosea.leftover.helper"
let leftoverAppBundleID = "id.hosea.leftover"

@objc protocol LeftoverHelperProtocol {
    func setSleepDisabled(_ disabled: Bool, reply: @escaping (Bool) -> Void)
}
