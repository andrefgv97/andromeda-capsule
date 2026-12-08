import SwiftUI

// MARK: - Botones de consola

enum TonoBoton {
    case principal, normal, peligro
}

/// Botón de consola: tecla de baquelita, o pulsador iluminado para la acción principal y el peligro.
struct EstiloBotonConsola: ButtonStyle {
    var tono: TonoBoton = .normal
    var ancho: CGFloat? = nil
    var expandir = false

    func makeBody(configuration: Configuration) -> some View {
        CuerpoBotonConsola(configuration: configuration, tono: tono, ancho: ancho, expandir: expandir)
    }
}

struct CuerpoBotonConsola: View {
    @EnvironmentObject var ajustes: Ajustes
    @Environment(\.isEnabled) private var habilitado
    let configuration: ButtonStyleConfiguration
    let tono: TonoBoton
    let ancho: CGFloat?
    let expandir: Bool

    var body: some View {
        let tema = ajustes.tema
        let presionado = configuration.isPressed
        let forma = RoundedRectangle(cornerRadius: 9, style: .continuous)
        let luz = colorLuz(tema)
        let iluminado = habilitado && tono != .normal
        configuration.label
            .textCase(.uppercase)
            .font(tema.rotulo(14))
            .tracking(1.0)
            .lineLimit(1)
            .foregroundStyle(colorTexto(tema))
            .padding(.horizontal, 16)
            .frame(minWidth: ancho, maxWidth: expandir ? CGFloat.infinity : nil, minHeight: 38)
            .background {
                ZStack {
                    forma.fill(LinearGradient(colors: [luz, luz.opacity(0.78)], startPoint: .top, endPoint: .bottom))
                    forma
                        .fill(LinearGradient(colors: [Color.white.opacity(presionado ? 0.04 : 0.26), Color.white.opacity(0)],
                                             startPoint: .top, endPoint: .center))
                        .padding(1.5)
                    TexturaGrano(opacidad: 0.14)
                        .clipShape(forma)
                }
            }
            .overlay(forma.strokeBorder(Color.black.opacity(0.55), lineWidth: 1))
            .shadow(color: iluminado ? luz.opacity(0.5) : Color.black.opacity(0.35),
                    radius: presionado ? 2 : 7, x: 0, y: presionado ? 1 : 3)
            .scaleEffect(presionado ? 0.97 : 1)
            .opacity(habilitado ? 1 : 0.42)
            .animation(.easeOut(duration: 0.12), value: presionado)
            .contentShape(forma)
    }

    private func colorLuz(_ tema: Tema) -> Color {
        switch tono {
        case .principal: return tema.acento
        case .peligro: return tema.peligro
        case .normal: return tema.oscuro ? Color(hex: 0x2A3033) : Color(hex: 0xF4E6EC)
        }
    }

    private func colorTexto(_ tema: Tema) -> Color {
        switch tono {
        case .principal: return tema.textoSobreAcento
        case .peligro: return Color.white
        case .normal: return tema.texto
        }
    }
}

// MARK: - Palanca

/// Interruptor de palanca con su luz testigo.
struct EstiloPalanca: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        CuerpoPalanca(configuration: configuration)
    }
}

struct CuerpoPalanca: View {
    @EnvironmentObject var ajustes: Ajustes
    @Environment(\.isEnabled) private var habilitado
    let configuration: ToggleStyleConfiguration

    var body: some View {
        let tema = ajustes.tema
        Button {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.5)) {
                configuration.isOn.toggle()
            }
            Sonidos.reproducir(.palanca)
        } label: {
            HStack(spacing: 12) {
                Palanca(encendida: configuration.isOn, luz: tema.exito)
                    .frame(width: 30, height: 40)
                configuration.label
                    .font(.system(size: 14))
                    .foregroundStyle(tema.texto)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(habilitado ? 1 : 0.45)
        .accessibilityValue(configuration.isOn ? ajustes.t("encendido", "on") : ajustes.t("apagado", "off"))
    }
}

struct Palanca: View {
    let encendida: Bool
    let luz: Color

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x30373A), Color(hex: 0x15191B)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8))
            Circle()
                .fill(encendida ? luz : Color(hex: 0x2B2F31))
                .frame(width: 5, height: 5)
                .shadow(color: encendida ? luz : Color.clear, radius: 3)
                .offset(x: 10, y: -14)
            // Tuerca de la que sale el vástago.
            Circle()
                .fill(RadialGradient(colors: [Color(hex: 0xF4F6F7), Color(hex: 0x8C9397), Color(hex: 0x4E5559)],
                                     center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 9))
                .frame(width: 15, height: 15)
            Capsule()
                .fill(LinearGradient(colors: [Color(hex: 0xFDFEFE), Color(hex: 0x9EA6AB)], startPoint: .leading, endPoint: .trailing))
                .frame(width: 5, height: 15)
                .offset(y: encendida ? -7 : 7)
            Circle()
                .fill(RadialGradient(colors: [Color.white, Color(hex: 0xA7AEB3), Color(hex: 0x5D6468)],
                                     center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 6))
                .frame(width: 9, height: 9)
                .offset(y: encendida ? -14 : 14)
                .shadow(color: Color.black.opacity(0.5), radius: 1, x: 0, y: 1)
        }
    }
}

// MARK: - Abortar, con tapa protectora

/// Botón de abortar bajo una tapa: primero se levanta la tapa, luego se pulsa.
struct BotonAbortar: View {
    @EnvironmentObject var ajustes: Ajustes
    let titulo: String
    let accion: () -> Void
    @State private var tapaAbierta = false

    var body: some View {
        ZStack {
            Button(titulo) {
                accion()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    tapaAbierta = false
                }
            }
            .buttonStyle(EstiloBotonConsola(tono: .peligro, ancho: 128))
            .disabled(!tapaAbierta)

            Tapa()
                .frame(width: 140, height: 46)
                .rotation3DEffect(.degrees(tapaAbierta ? -112 : 0), axis: (x: 1, y: 0, z: 0), anchor: .top, perspective: 0.55)
                .opacity(tapaAbierta ? 0.35 : 1)
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.62)) {
                        tapaAbierta = true
                    }
                    Sonidos.reproducir(.palanca)
                }
                .allowsHitTesting(!tapaAbierta)
                .help(ajustes.t("Levanta la tapa para poder abortar", "Lift the cover to abort"))
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel(ajustes.t("Tapa de abortar", "Abort cover"))
        }
        .task(id: tapaAbierta) {
            guard tapaAbierta else { return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                tapaAbierta = false
            }
        }
    }
}

/// Tapa de plástico rojo translúcido con franjas de advertencia y bisagra arriba.
struct Tapa: View {
    var body: some View {
        let forma = RoundedRectangle(cornerRadius: 10, style: .continuous)
        ZStack(alignment: .top) {
            forma.fill(Color(hex: 0xFF5A4A, opacidad: 0.2))
            Canvas { ctx, tam in
                var franjas = Path()
                var x: CGFloat = -tam.height
                while x < tam.width {
                    franjas.move(to: CGPoint(x: x, y: tam.height))
                    franjas.addLine(to: CGPoint(x: x + tam.height, y: 0))
                    franjas.addLine(to: CGPoint(x: x + tam.height + 7, y: 0))
                    franjas.addLine(to: CGPoint(x: x + 7, y: tam.height))
                    franjas.closeSubpath()
                    x += 16
                }
                ctx.fill(franjas, with: .color(Color(hex: 0xF5C518, opacidad: 0.45)))
            }
            .clipShape(forma)
            forma.fill(LinearGradient(colors: [Color.white.opacity(0.35), Color.white.opacity(0.02)], startPoint: .top, endPoint: .bottom))
            forma.strokeBorder(Color.white.opacity(0.45), lineWidth: 1)
            // La bisagra se monta sobre el borde superior de la tapa.
            Capsule()
                .fill(LinearGradient(colors: [Color(hex: 0xE8EBED), Color(hex: 0x7D858A)], startPoint: .top, endPoint: .bottom))
                .frame(height: 5)
                .padding(.horizontal, 12)
                .offset(y: -2)
        }
    }
}

// MARK: - Anunciadores

/// Lámpara del panel de anunciadores: se enciende con el color de su estado.
struct Anunciador: View {
    @EnvironmentObject var ajustes: Ajustes
    let texto: String
    let activo: Bool
    let color: Color
    var parpadea = false

    var body: some View {
        if activo && parpadea {
            TimelineView(.periodic(from: .now, by: 0.5)) { contexto in
                lampara(encendida: Int(contexto.date.timeIntervalSinceReferenceDate * 2) % 2 == 0)
            }
        } else {
            lampara(encendida: activo)
        }
    }

    private func lampara(encendida: Bool) -> some View {
        let forma = RoundedRectangle(cornerRadius: 4, style: .continuous)
        return Text(texto)
            .textCase(.uppercase)
            .font(ajustes.tema.rotulo(11))
            .tracking(1.1)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(encendida ? Color.black.opacity(0.8) : Color.white.opacity(0.3))
            .padding(.horizontal, 8)
            .frame(minWidth: 70, minHeight: 26)
            .background(
                ZStack {
                    forma.fill(encendida ? color : Color(hex: 0x1A1E20))
                    forma.fill(LinearGradient(colors: [Color.white.opacity(encendida ? 0.38 : 0.07), Color.white.opacity(0)],
                                              startPoint: .top, endPoint: .bottom))
                }
            )
            .overlay(forma.strokeBorder(Color.black.opacity(0.65), lineWidth: 1))
            .shadow(color: encendida ? color.opacity(0.65) : Color.clear, radius: 6)
    }
}

// MARK: - Medidor de oxígeno (RAM)

/// Medidor de aguja: muestra cuánta RAM le presta tu Mac a la cápsula.
struct MedidorOxigeno: View {
    @EnvironmentObject var ajustes: Ajustes
    let fraccion: Double
    let valor: String
    let detalle: String

    var body: some View {
        let tema = ajustes.tema
        let limitada = min(max(fraccion, 0), 1)
        GeometryReader { geo in
            let lado = min(geo.size.width, geo.size.height)
            ZStack {
                Circle()
                    .fill(AngularGradient(gradient: Gradient(colors: [
                        Color(hex: 0xE9ECEE), Color(hex: 0x7A8287), Color(hex: 0xD3D8DB),
                        Color(hex: 0x5E666B), Color(hex: 0xE9ECEE)
                    ]), center: .center))
                // Sin `inset(by:)` (ver ParcheMision): el círculo en su propio marco.
                Circle()
                    .fill(RadialGradient(colors: [Color(hex: 0x1E2426), Color(hex: 0x0B0E0F)],
                                         center: .center, startRadius: 0, endRadius: lado / 2))
                    .padding(8)
                TexturaGrano(opacidad: 0.10)
                    .clipShape(Circle())
                    .padding(8)
                Escala(color: Color(hex: 0xEAE6D8), alerta: tema.peligro)
                    .padding(16)
                VStack(spacing: 1) {
                    Text(valor)
                        .font(.system(size: 18, weight: .bold, design: .monospaced))
                        .foregroundStyle(tema.lectura)
                        .shadow(color: tema.lectura.opacity(0.5), radius: 4)
                    Text(detalle)
                        .font(.system(size: 11))
                        .foregroundStyle(Color(hex: 0xA9B3AD))
                }
                .offset(y: lado * 0.25)
                Aguja()
                    .fill(LinearGradient(colors: [tema.acento, tema.acento.opacity(0.75)], startPoint: .top, endPoint: .bottom))
                    .frame(width: lado * 0.8, height: lado * 0.8)
                    .shadow(color: Color.black.opacity(0.6), radius: 2, x: 1, y: 2)
                    .rotationEffect(.degrees(-120 + 240 * limitada))
                Circle()
                    .fill(RadialGradient(colors: [Color(hex: 0xF4F6F7), Color(hex: 0x7C8489), Color(hex: 0x3E4549)],
                                         center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 11))
                    .frame(width: 18, height: 18)
                Ellipse()
                    .fill(LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .frame(width: lado * 0.62, height: lado * 0.3)
                    .offset(x: -lado * 0.08, y: -lado * 0.22)
                    .allowsHitTesting(false)
            }
            .frame(width: lado, height: lado)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
        .animation(.spring(response: 0.9, dampingFraction: 0.55), value: limitada)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ajustes.t("RAM prestada a la cápsula", "RAM lent to the capsule"))
        .accessibilityValue("\(valor) \(detalle)")
    }
}

/// Marcas de 0 a 100 % en un arco de 240°, con zona roja al principio.
struct Escala: View {
    let color: Color
    let alerta: Color

    var body: some View {
        Canvas { ctx, tam in
            let centro = CGPoint(x: tam.width / 2, y: tam.height / 2)
            let r = min(tam.width, tam.height) / 2

            func punto(_ grados: Double, _ radio: CGFloat) -> CGPoint {
                // 0° apunta hacia arriba y crece en el sentido del reloj.
                let rad = (grados - 90) * Double.pi / 180
                return CGPoint(x: centro.x + CGFloat(cos(rad)) * radio, y: centro.y + CGFloat(sin(rad)) * radio)
            }

            var zona = Path()
            var grados = -120.0
            zona.move(to: punto(grados, r - 4))
            while grados < -60 {
                grados += 2
                zona.addLine(to: punto(grados, r - 4))
            }
            ctx.stroke(zona, with: .color(alerta.opacity(0.85)), style: StrokeStyle(lineWidth: 5, lineCap: .butt))

            for i in 0...24 {
                let fraccion = Double(i) / 24
                let angulo = -120 + 240 * fraccion
                let mayor = i % 6 == 0
                let largo: CGFloat = mayor ? 14 : 7
                var marca = Path()
                marca.move(to: punto(angulo, r - 2))
                marca.addLine(to: punto(angulo, r - 2 - largo))
                ctx.stroke(marca, with: .color(color.opacity(mayor ? 0.95 : 0.6)), lineWidth: mayor ? 2.2 : 1.2)
                if mayor {
                    let numero = ctx.resolve(Text("\(Int(fraccion * 100))")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(color.opacity(0.9)))
                    ctx.draw(numero, at: punto(angulo, r - 30))
                }
            }
        }
    }
}

/// Aguja con contrapeso; gira alrededor del centro de su marco.
struct Aguja: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        var p = Path()
        p.move(to: CGPoint(x: c.x - 3.2, y: c.y))
        p.addLine(to: CGPoint(x: c.x - 0.9, y: c.y - r * 0.92))
        p.addLine(to: CGPoint(x: c.x + 0.9, y: c.y - r * 0.92))
        p.addLine(to: CGPoint(x: c.x + 3.2, y: c.y))
        p.addLine(to: CGPoint(x: c.x + 2.4, y: c.y + r * 0.2))
        p.addLine(to: CGPoint(x: c.x - 2.4, y: c.y + r * 0.2))
        p.closeSubpath()
        return p
    }
}

// MARK: - Tiempo de misión y cuenta regresiva

struct TiempoMision: View {
    @EnvironmentObject var ajustes: Ajustes
    let inicio: Date?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { contexto in
            Text(texto(contexto.date))
                .font(.system(size: 18, weight: .bold, design: .monospaced))
                .foregroundStyle(ajustes.tema.lectura)
                .shadow(color: ajustes.tema.lectura.opacity(0.5), radius: 6)
        }
        // Vidrio oscuro detrás, como las lecturas de telemetría: el fósforo se lee igual sobre un panel claro.
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.black.opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
        .accessibilityLabel(ajustes.t("Tiempo de misión", "Mission elapsed time"))
    }

    private func texto(_ ahora: Date) -> String {
        guard let inicio = inicio else { return "T+ --:--:--" }
        let s = max(0, Int(ahora.timeIntervalSince(inicio)))
        return String(format: "T+ %02d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
    }
}

/// T−3, T−2, T−1… ¡despegue! Aparece sobre la pantalla al lanzar.
struct CuentaRegresiva: View {
    @EnvironmentObject var ajustes: Ajustes
    let inicio: Date
    @State private var visible = true

    var body: some View {
        ZStack {
            if visible {
                TimelineView(.periodic(from: inicio, by: 0.1)) { contexto in
                    letrero(contexto.date.timeIntervalSince(inicio))
                }
                .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .task {
            try? await Task.sleep(nanoseconds: 3_800_000_000)
            withAnimation(.easeOut(duration: 0.4)) {
                visible = false
            }
        }
    }

    private func texto(_ transcurrido: Double) -> String {
        if transcurrido < 0.9 { return "T−3" }
        if transcurrido < 1.8 { return "T−2" }
        if transcurrido < 2.7 { return "T−1" }
        return ajustes.t("¡DESPEGUE!", "LIFTOFF!")
    }

    private func letrero(_ transcurrido: Double) -> some View {
        let tema = ajustes.tema
        return Text(texto(transcurrido))
            .font(tema.titulo(64))
            .foregroundStyle(tema.acento)
            .shadow(color: tema.acento.opacity(0.7), radius: 18)
            .padding(.horizontal, 36)
            .padding(.vertical, 18)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
