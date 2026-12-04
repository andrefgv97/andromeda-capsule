import AppKit

/// Tonos Quindar (los pitidos de 2525 y 2475 Hz de las transmisiones del Apollo) y el clic de las palancas.
enum Sonido: String {
    case quindarInicio = "quindar-inicio"
    case quindarFin = "quindar-fin"
    case palanca = "palanca"
}

enum Sonidos {
    private static var cache: [Sonido: NSSound] = [:]

    static func reproducir(_ sonido: Sonido) {
        guard Ajustes.compartidos.sonidos else { return }
        if let existente = cache[sonido] {
            existente.stop()
            existente.play()
            return
        }
        guard let url = Bundle.main.url(forResource: sonido.rawValue, withExtension: "wav"),
              let nuevo = NSSound(contentsOf: url, byReference: true) else { return }
        nuevo.volume = 0.55
        cache[sonido] = nuevo
        nuevo.play()
    }
}
