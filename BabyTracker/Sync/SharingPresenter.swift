import UIKit
import CloudKit

/// Shows the system sheet for inviting caregivers and managing who has access.
@MainActor
enum SharingPresenter {
    private static var delegate: SharingDelegate?

    static func present(share: CKShare, sync: FamilySync, title: String) {
        let controller = UICloudSharingController(share: share, container: sync.container)
        controller.availablePermissions = [.allowReadWrite, .allowPrivate]
        let delegate = SharingDelegate(title: title, sync: sync)
        self.delegate = delegate
        controller.delegate = delegate

        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        guard var top = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController else { return }
        while let presented = top.presentedViewController { top = presented }
        controller.popoverPresentationController?.sourceView = top.view
        top.present(controller, animated: true)
    }
}

private final class SharingDelegate: NSObject, UICloudSharingControllerDelegate {
    let title: String
    weak var sync: FamilySync?

    init(title: String, sync: FamilySync) {
        self.title = title
        self.sync = sync
    }

    func itemTitle(for csc: UICloudSharingController) -> String? {
        title
    }

    func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: Error) {
        Task { @MainActor in self.sync?.report(error) }
    }

    func cloudSharingControllerDidSaveShare(_ csc: UICloudSharingController) {
        Task { @MainActor in self.sync?.shareDidChange() }
    }

    func cloudSharingControllerDidStopSharing(_ csc: UICloudSharingController) {
        Task { @MainActor in self.sync?.shareWasStopped() }
    }
}
