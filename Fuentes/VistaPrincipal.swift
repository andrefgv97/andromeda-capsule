import SwiftUI

/// La sala de control: fondo mural, consola lateral con las misiones y la cápsula elegida.
struct VistaPrincipal: View {
    @EnvironmentObject var biblioteca: Biblioteca
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject private var modo = ModoPantallaCompleta.compartido
    @State private var mostrarTutorial = false

    var body: some View {
        let tema = ajustes.tema
        let pantallaVisible = biblioteca.seleccion.map { biblioteca.activas.contains($0) } ?? false
        // A pantalla completa solo queda la pantalla de la cápsula: sin fondo, barra lateral ni márgenes.
        let completa = modo.soloPantalla && pantallaVisible
        let enOrbita = biblioteca.seleccion.flatMap { biblioteca.control($0) }
        ZStack {
            if completa {
                Color.black
                    .ignoresSafeArea()
            } else {
                FondoTema(enReposo: pantallaVisible)
            }
            HStack(alignment: .top, spacing: completa ? 0 : 14) {
                if !completa {
                    BarraLateral(mostrarTutorial: $mostrarTutorial)
                        .frame(width: 290)
                }
                contenido
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(completa ? 0 : 14)
            if completa || modo.muestra, let control = enOrbita {
                CapaPantallaCompleta(modo: modo, control: control)
            }
            if let mensaje = biblioteca.trabajando {
                AvisoTrabajando(mensaje: mensaje)
                    .transition(.opacity)
            }
        }
        .background(LectorVentana().frame(width: 0, height: 0))
        .onChange(of: pantallaVisible) { _, visible in
            if !visible {
                modo.capsulaFueraDeOrbita()
            }
        }
        .preferredColorScheme(tema.oscuro ? .dark : .light)
        .tint(tema.acento)
        .sheet(isPresented: $biblioteca.mostrarNuevaCapsula) {
            FormularioCapsula(original: nil)
                .environmentObject(biblioteca)
                .environmentObject(ajustes)
        }
        .sheet(item: $biblioteca.capsulaEnEdicion) { config in
            FormularioCapsula(original: config)
                .environmentObject(biblioteca)
                .environmentObject(ajustes)
        }
        .sheet(isPresented: $mostrarTutorial) {
            VistaTutorial()
                .environmentObject(ajustes)
        }
        .alert(ajustes.t("Algo salió mal", "Something went wrong"), isPresented: alertaVisible) {
            Button(ajustes.t("Entendido", "Got it"), role: .cancel) { }
        } message: {
            Text(biblioteca.mensajeError ?? "")
        }
    }

    @ViewBuilder
    private var contenido: some View {
        if let config = biblioteca.seleccionada, let control = biblioteca.control(config.id) {
            VistaCapsula(control: control)
                .id(config.id)
        } else {
            VistaVacia(mostrarTutorial: $mostrarTutorial)
        }
    }

    private var alertaVisible: Binding<Bool> {
        Binding(
            get: { biblioteca.mensajeError != nil },
            set: { visible in
                if !visible { biblioteca.mensajeError = nil }
            })
    }
}

/// Plataforma vacía: el parche de la misión espera a la primera cápsula.
struct VistaVacia: View {
    @EnvironmentObject var biblioteca: Biblioteca
    @EnvironmentObject var ajustes: Ajustes
    @Binding var mostrarTutorial: Bool

    var body: some View {
        let a = ajustes
        let tema = a.tema
        HStack(alignment: .center, spacing: 36) {
            ParcheMision(nombre: "Andromeda", tamano: 220)
            VStack(alignment: .leading, spacing: 14) {
                Rotulo(texto: a.t("Plataforma libre", "Pad is clear"))
                Text(a.t("Prepara tu primera cápsula", "Prepare your first capsule"))
                    .font(tema.titulo(44))
                    .foregroundStyle(tema.texto)
                    .fixedSize(horizontal: false, vertical: true)
                Text(a.t(
                    "Cada cápsula es un Linux completo que corre dentro de tu Mac, con su propio disco y su propia pantalla. Para empezar necesitas la imagen ISO del sistema que quieras instalar, o la app te descarga Andromeda Linux.",
                    "Each capsule is a full Linux running inside your Mac, with its own disk and its own screen. To start you need the ISO image of the system you want to install, or the app downloads Andromeda Linux for you."))
                    .font(.system(size: 14))
                    .foregroundStyle(tema.textoSuave)
                    .frame(maxWidth: 470, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button(a.t("Nueva cápsula", "New capsule")) {
                        biblioteca.mostrarNuevaCapsula = true
                    }
                    .buttonStyle(EstiloBotonConsola(tono: .principal))
                    Button(a.t("Primeros pasos", "Getting started")) {
                        mostrarTutorial = true
                    }
                    .buttonStyle(EstiloBotonConsola(tono: .normal))
                }
                .padding(.top, 6)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .panelConsola()
    }
}
