import AVKit

/// Ce que le contrôleur commun attend des menus du lecteur. Ceux de la télé passent par des API
/// absentes de l'iPhone ; l'iPhone se sert pour l'instant des seules commandes du système.
final class PlayerMenus {
    weak var controller: PlayerController?

    func attach(_ viewController: AVPlayerViewController) {}
    func refresh() {}
    func refreshContextualActions() {}
    func setTransportBar(_ shown: Bool) {}
}
