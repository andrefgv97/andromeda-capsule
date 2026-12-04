import SwiftUI
import Virtualization

/// Consola lateral: placa con el nombre, lista de misiones y ajustes de la cabina.
struct BarraLateral: View {
    @EnvironmentObject var biblioteca: Biblioteca
    @EnvironmentObject var ajustes: Ajustes
    @Binding var mostrarTutorial: Bool

    var body: some View {
        let a = ajustes
        VStack(alignment: .leading, spacing: 14) {
            PlacaNombre()
            VStack(alignment: .leading, spacing: 10) {
                Rotulo(texto: a.t("Misiones", "Missions"))
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(biblioteca.capsulas) { config in
                            if let control = biblioteca.control(config.id) {
                                FilaCapsula(control: control, seleccionada: biblioteca.seleccion == config.id) {
                                    biblioteca.seleccion = config.id
                                }
                            }
                        }
                    }
                }
                .frame(maxHeight: .infinity)
                Button(a.t("Nueva cápsula", "New capsule")) {
                    biblioteca.mostrarNuevaCapsula = true
                }
                .buttonStyle(EstiloBotonConsola(tono: .principal, expandir: true))
                Button(a.t("Importar cápsula…", "Import capsule…")) {
                    biblioteca.importar()
                }
                .buttonStyle(EstiloBotonConsola(tono: .normal, expandir: true))
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .panelConsola()
            PanelAjustes(mostrarTutorial: $mostrarTutorial)
        }
    }
}

struct PlacaNombre: View {
    @EnvironmentObject var ajustes: Ajustes

    var body: some View {
        let tema = ajustes.tema
        HStack(spacing: 12) {
            IconoCapsula()
                .frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 0) {
                Text("ANDROMEDA")
                    .font(tema.rotulo(11))
                    .tracking(3)
                    .foregroundStyle(tema.textoSuave)
                Text("CAPSULE")
                    .font(tema.titulo(30))
                    .foregroundStyle(tema.texto)
            }
            Spacer(minLength: 0)
        }
        .panelConsola(relleno: 14)
    }
}

struct FilaCapsula: View {
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject var control: ControladorCapsula
    let seleccionada: Bool
    let accion: () -> Void

    var body: some View {
        let tema = ajustes.tema
        let forma = RoundedRectangle(cornerRadius: 10, style: .continuous)
        Button(action: accion) {
            HStack(spacing: 10) {
                ParcheMision(nombre: control.config.nombre, tamano: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(control.config.nombre)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(tema.texto)
                        .lineLimit(1)
                    Text(control.textoEstado(ajustes))
                        .font(.system(size: 11))
                        .foregroundStyle(tema.textoSuave)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                LuzEstado(control: control)
            }
            .padding(8)
            .background(forma.fill(seleccionada ? tema.acento.opacity(0.16) : Color.clear))
            .overlay(forma.strokeBorder(seleccionada ? tema.acento.opacity(0.6) : Color.clear, lineWidth: 1))
            .contentShape(forma)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(control.config.nombre), \(control.textoEstado(ajustes))")
    }
}

/// Foco de estado: verde en órbita, ámbar en pausa o en transición, rojo con falla.
struct LuzEstado: View {
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject var control: ControladorCapsula

    var body: some View {
        let color = colorLuz(ajustes.tema)
        Circle()
            .fill(RadialGradient(colors: [Color.white.opacity(0.9), color], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 7))
            .frame(width: 11, height: 11)
            .overlay(Circle().strokeBorder(Color.black.opacity(0.5), lineWidth: 1))
            .shadow(color: color.opacity(control.estaActiva ? 0.9 : 0), radius: 5)
    }

    private func colorLuz(_ tema: Tema) -> Color {
        switch control.estado {
        case .running:
            return tema.exito
        case .error:
            return tema.peligro
        case .stopped:
            if control.desconectada { return tema.peligro.opacity(0.55) }
            return control.tieneEstadoGuardado ? tema.lectura.opacity(0.7) : Color(hex: 0x3A4245)
        default:
            return tema.acento
        }
    }
}

struct PanelAjustes: View {
    @EnvironmentObject var ajustes: Ajustes
    @Binding var mostrarTutorial: Bool

    var body: some View {
        let a = ajustes
        let tema = a.tema
        VStack(alignment: .leading, spacing: 10) {
            Rotulo(texto: a.t("Cabina", "Cockpit"))
            Picker(a.t("Tema", "Theme"), selection: $ajustes.temaID) {
                ForEach(TemaID.allCases) { id in
                    Text(Tema.de(id).nombre(a.idioma)).tag(id)
                }
            }
            .pickerStyle(.menu)
            VStack(alignment: .leading, spacing: 4) {
                Text(a.t("Transparencia de paneles", "Panel transparency"))
                    .font(.system(size: 12))
                    .foregroundStyle(tema.textoSuave)
                Slider(value: transparencia, in: 0...0.75)
            }
            Toggle(a.t("Fondo animado", "Animated background"), isOn: $ajustes.fondoAnimado)
                .toggleStyle(EstiloPalanca())
            Toggle(a.t("Sonidos de misión", "Mission sounds"), isOn: $ajustes.sonidos)
                .toggleStyle(EstiloPalanca())
            HStack(spacing: 8) {
                Picker(a.t("Idioma", "Language"), selection: $ajustes.idioma) {
                    ForEach(Idioma.allCases) { idioma in
                        Text(idioma.etiqueta).tag(idioma)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 92)
                Spacer(minLength: 0)
                Button(a.t("Manual", "Manual")) {
                    mostrarTutorial = true
                }
                .buttonStyle(EstiloBotonConsola(tono: .normal))
            }
        }
        .panelConsola()
    }

    private var transparencia: Binding<Double> {
        Binding(
            get: { 1 - ajustes.opacidadPaneles },
            set: { valor in ajustes.opacidadPaneles = 1 - valor })
    }
}
