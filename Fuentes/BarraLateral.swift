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
            PlacaArranqueSeguro()
            PlacaActualizacion()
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
    @EnvironmentObject var actualizador: Actualizador
    /// El modo (claro u oscuro) que la ventana ya tiene aplicado.
    @Environment(\.colorScheme) private var esquema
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
            // Se vuelve a crear cuando la ventana ya cambió de modo: si no, se queda con los colores del modo anterior.
            .id(esquema)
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
            Toggle(a.t("Actualizar sola", "Update automatically"), isOn: $ajustes.actualizarSola)
                .toggleStyle(EstiloPalanca())
            HStack(alignment: .center, spacing: 8) {
                Text(actualizador.textoEstado(a))
                    .font(.system(size: 11))
                    .foregroundStyle(tema.textoSuave)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button(a.t("Buscar", "Check")) {
                    actualizador.buscar(manual: true)
                }
                .buttonStyle(EstiloBotonConsola(tono: .normal))
                .disabled(actualizador.ocupado)
            }
            if actualizador.necesitaLlave || actualizador.tieneLlave {
                CampoLlave()
            }
            HStack(spacing: 8) {
                Picker(a.t("Idioma", "Language"), selection: $ajustes.idioma) {
                    ForEach(Idioma.allCases) { idioma in
                        Text(idioma.etiqueta).tag(idioma)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 92)
                .id(esquema)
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

// MARK: - Actualizaciones

/// Aviso de versión nueva: llega como una transmisión desde la Tierra.
struct PlacaActualizacion: View {
    @EnvironmentObject var ajustes: Ajustes
    @EnvironmentObject var biblioteca: Biblioteca
    @EnvironmentObject var actualizador: Actualizador

    var body: some View {
        let a = ajustes
        let tema = a.tema
        if let version = actualizador.versionLista {
            VStack(alignment: .leading, spacing: 8) {
                Anunciador(texto: a.t("Transmisión", "Transmission"), activo: true, color: tema.exito, parpadea: true)
                Text(a.t("Llegó la versión \(version)", "Version \(version) arrived"))
                    .font(tema.titulo(22))
                    .foregroundStyle(tema.texto)
                Text(a.actualizarSola
                     ? a.t("Se instala sola cuando cierres la app.", "It installs itself when you quit the app.")
                     : a.t("Reinicia la app para instalarla.", "Restart the app to install it."))
                    .font(.system(size: 12))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
                if let aviso = actualizador.avisoInstalacion {
                    Text(aviso)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(tema.peligro)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button(a.t("Reiniciar y actualizar", "Restart and update")) {
                    actualizador.reiniciarYActualizar()
                }
                .buttonStyle(EstiloBotonConsola(tono: .principal, expandir: true))
                .disabled(!biblioteca.activas.isEmpty)
                .help(biblioteca.activas.isEmpty
                      ? a.t("Cierra la app y la abre ya actualizada.", "Quits the app and opens it already updated.")
                      : a.t("Apaga o suspende las cápsulas en órbita antes de actualizar.",
                            "Shut down or suspend the capsules in orbit before updating."))
            }
            .panelConsola(relleno: 14)
        }
    }
}

/// Una llave de GitHub de solo lectura, por si el repositorio es privado.
struct CampoLlave: View {
    @EnvironmentObject var ajustes: Ajustes
    @EnvironmentObject var actualizador: Actualizador
    @State private var texto = ""

    var body: some View {
        let a = ajustes
        let tema = a.tema
        VStack(alignment: .leading, spacing: 6) {
            Text(actualizador.tieneLlave
                 ? a.t("Llave de GitHub guardada en esta Mac.", "GitHub key saved on this Mac.")
                 : a.t("Repositorio privado: pega una llave de GitHub de solo lectura.", "Private repository: paste a read-only GitHub key."))
                .font(.system(size: 11))
                .foregroundStyle(tema.textoSuave)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                SecureField("github_pat_…", text: $texto)
                    .textFieldStyle(.roundedBorder)
                Button(a.t("Guardar", "Save")) {
                    actualizador.guardarLlave(texto)
                    texto = ""
                }
                .disabled(texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if actualizador.tieneLlave {
                    Button(a.t("Borrar", "Remove")) {
                        actualizador.guardarLlave("")
                    }
                }
            }
        }
    }
}

// MARK: - Arranque seguro

/// Aviso de que la app abrió en arranque seguro porque la vez anterior se cerró sola al abrir.
struct PlacaArranqueSeguro: View {
    @EnvironmentObject var ajustes: Ajustes

    var body: some View {
        let a = ajustes
        let tema = a.tema
        if a.arranqueSeguro {
            VStack(alignment: .leading, spacing: 8) {
                Anunciador(texto: a.t("Arranque seguro", "Safe start"), activo: true, color: tema.acento)
                Text(a.t("La vez pasada la app se cerró sola al abrir. Para que pudieras entrar, volví al tema Sala de control y dejé el fondo sin dibujo.",
                         "Last time the app closed by itself while opening. So you could get in, I went back to the Control Room theme and left the background blank."))
                    .font(.system(size: 12))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
                Button(a.t("Volver a la normalidad", "Back to normal")) {
                    a.arranqueSeguro = false
                }
                .buttonStyle(EstiloBotonConsola(tono: .normal, expandir: true))
            }
            .panelConsola(relleno: 14)
        }
    }
}
