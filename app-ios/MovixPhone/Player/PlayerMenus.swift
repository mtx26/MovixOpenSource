import AVKit
import Observation

/// Ce que le contrôleur commun attend des menus du lecteur. Sur la télé, ils vivent dans le lecteur
/// du système ; ici, les feuilles se relisent quand `revision` change.
@Observable
final class PlayerMenus {
    @ObservationIgnored weak var controller: PlayerController?
    private(set) var revision = 0

    func attach(_ viewController: AVPlayerViewController) {}
    func refresh() { revision += 1 }
    func refreshContextualActions() {}
    func setTransportBar(_ shown: Bool) {}
}
