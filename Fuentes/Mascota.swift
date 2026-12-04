import SwiftUI

/// Bip, el satélite de la tripulación: flota, parpadea y su antena late con el color del tema.
struct Bip: View {
    @EnvironmentObject var ajustes: Ajustes
    var tamano: CGFloat = 150

    static let inicio = Date()

    var body: some View {
        let luz = ajustes.tema.acento
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { contexto in
            let t = contexto.date.timeIntervalSince(Bip.inicio)
            Canvas { ctx, tam in
                Bip.dibujar(&ctx, tam, t: t, luz: luz)
            }
        }
        .frame(width: tamano, height: tamano)
        .accessibilityLabel(ajustes.t("Bip, el satélite mascota", "Bip, the mascot satellite"))
    }

    static func dibujar(_ ctx: inout GraphicsContext, _ tam: CGSize, t: Double, luz: Color) {
        let w = tam.width
        let h = tam.height
        let r = min(w, h) * 0.22
        let flota = CGFloat(sin(t * 1.3)) * h * 0.025
        ctx.translateBy(x: w / 2, y: h * 0.47 + flota)
        ctx.rotate(by: .radians(sin(t * 0.8) * 0.06))

        let metal = GraphicsContext.Shading.linearGradient(
            Gradient(colors: [Color(hex: 0xF0F2F3), Color(hex: 0x7F878C)]),
            startPoint: CGPoint(x: -r, y: 0), endPoint: CGPoint(x: r, y: 0))
        let grosorAntena = max(1.5, r * 0.055)

        // Cuatro antenas hacia atrás y abajo. Nacen dentro del cuerpo para que se vean unidas.
        for grados in [118.0, 136.0, 44.0, 62.0] {
            let a = grados * Double.pi / 180
            let dx = CGFloat(cos(a))
            let dy = CGFloat(sin(a))
            var antena = Path()
            antena.move(to: CGPoint(x: dx * r * 0.6, y: dy * r * 0.6))
            antena.addLine(to: CGPoint(x: dx * r * 2.25, y: dy * r * 2.25))
            ctx.stroke(antena, with: metal, style: StrokeStyle(lineWidth: grosorAntena, lineCap: .round))
        }

        // Mástil con el foco: el foco se encima en la punta del mástil.
        var mastil = Path()
        mastil.move(to: CGPoint(x: 0, y: -r * 0.9))
        mastil.addLine(to: CGPoint(x: 0, y: -r * 1.38))
        ctx.stroke(mastil, with: metal, style: StrokeStyle(lineWidth: max(1.5, r * 0.07), lineCap: .round))
        let pulso = 0.55 + 0.45 * sin(t * 3.2)
        let rFoco = r * 0.13
        let centroFoco = CGPoint(x: 0, y: -r * 1.45)
        ctx.fill(Path(ellipseIn: CGRect(x: centroFoco.x - rFoco * 2.4, y: centroFoco.y - rFoco * 2.4, width: rFoco * 4.8, height: rFoco * 4.8)),
                 with: .radialGradient(Gradient(colors: [luz.opacity(0.5 * pulso), luz.opacity(0)]),
                                       center: centroFoco, startRadius: 0, endRadius: rFoco * 2.4))
        ctx.fill(Path(ellipseIn: CGRect(x: centroFoco.x - rFoco, y: centroFoco.y - rFoco, width: rFoco * 2, height: rFoco * 2)),
                 with: .radialGradient(Gradient(colors: [Color.white, luz]),
                                       center: CGPoint(x: centroFoco.x - rFoco * 0.3, y: centroFoco.y - rFoco * 0.3),
                                       startRadius: 0, endRadius: rFoco * 1.2))

        // Cuerpo esférico de metal pulido.
        let cuerpo = Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
        ctx.fill(cuerpo, with: .radialGradient(
            Gradient(colors: [Color(hex: 0xFFFFFF), Color(hex: 0xC9CFD3), Color(hex: 0x7B848A), Color(hex: 0x4A5257)]),
            center: CGPoint(x: -r * 0.35, y: -r * 0.4), startRadius: 0, endRadius: r * 1.55))

        // Costura del casco: solo se ve la mitad delantera, abajo de la cara.
        var costura = ctx
        costura.clip(to: cuerpo)
        costura.clip(to: Path(CGRect(x: -r, y: r * 0.55, width: r * 2, height: r)))
        costura.stroke(Path(ellipseIn: CGRect(x: -r, y: r * 0.55 - r * 0.16, width: r * 2, height: r * 0.32)),
                       with: .color(Color.black.opacity(0.28)), lineWidth: max(1, r * 0.03))

        ctx.stroke(cuerpo, with: .linearGradient(
            Gradient(colors: [Color.white.opacity(0.7), Color.white.opacity(0)]),
            startPoint: CGPoint(x: -r, y: -r), endPoint: CGPoint(x: r * 0.2, y: r * 0.2)), lineWidth: max(1, r * 0.04))
        ctx.fill(Path(ellipseIn: CGRect(x: -r * 0.62, y: -r * 0.66, width: r * 0.42, height: r * 0.26)),
                 with: .color(Color.white.opacity(0.75)))

        // Cara: ojos con brillo (o cerrados al parpadear), mejillas y sonrisa.
        let parpadea = t.truncatingRemainder(dividingBy: 4.6) < 0.13
        let tinta = Color(hex: 0x1B1F22)
        for lado in [-1.0, 1.0] {
            let ex = CGFloat(lado) * r * 0.34
            let ey = -r * 0.04
            if parpadea {
                var ojo = Path()
                ojo.move(to: CGPoint(x: ex - r * 0.1, y: ey))
                ojo.addQuadCurve(to: CGPoint(x: ex + r * 0.1, y: ey), control: CGPoint(x: ex, y: ey + r * 0.07))
                ctx.stroke(ojo, with: .color(tinta), style: StrokeStyle(lineWidth: max(1.5, r * 0.05), lineCap: .round))
            } else {
                ctx.fill(Path(ellipseIn: CGRect(x: ex - r * 0.095, y: ey - r * 0.135, width: r * 0.19, height: r * 0.27)),
                         with: .color(tinta))
                ctx.fill(Path(ellipseIn: CGRect(x: ex - r * 0.05, y: ey - r * 0.1, width: r * 0.07, height: r * 0.07)),
                         with: .color(Color.white.opacity(0.95)))
            }
            let mx = CGFloat(lado) * r * 0.56
            ctx.fill(Path(ellipseIn: CGRect(x: mx - r * 0.11, y: r * 0.1, width: r * 0.22, height: r * 0.13)),
                     with: .color(Color(hex: 0xFF8FA3, opacidad: 0.35)))
        }
        var sonrisa = Path()
        sonrisa.move(to: CGPoint(x: -r * 0.2, y: r * 0.2))
        sonrisa.addQuadCurve(to: CGPoint(x: r * 0.2, y: r * 0.2), control: CGPoint(x: 0, y: r * 0.42))
        ctx.stroke(sonrisa, with: .color(tinta), style: StrokeStyle(lineWidth: max(1.5, r * 0.06), lineCap: .round))
    }
}
