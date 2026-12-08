import SwiftUI
import AppKit

// MARK: - En tierra: el paquete QEMU

/// En la lista de prevuelo de una cápsula de Windows: si QEMU ya está en esta Mac, o el botón para descargarlo.
struct EstadoPaqueteQEMU: View {
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject private var motor = MotorQEMU.compartido

    var body: some View {
        let a = ajustes
        let tema = a.tema
        VStack(alignment: .leading, spacing: 8) {
            switch motor.paquete {
            case .listo:
                Text(a.t("QEMU está listo en esta Mac. Cada vez que lances la cápsula, Windows se abre en su propia ventana.",
                         "QEMU is ready on this Mac. Every time you launch the capsule, Windows opens in its own window."))
                    .font(.system(size: 13))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
            case .faltaDescargar:
                Text(a.t("Windows corre con QEMU, que no viene dentro de la app. Se descarga una sola vez (\(textoTamano)), se revisa y queda guardado en esta Mac.",
                         "Windows runs on QEMU, which doesn't come inside the app. It downloads once (\(textoTamano)), gets checked and stays on this Mac."))
                    .font(.system(size: 13))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
                Button(a.t("Descargar QEMU", "Download QEMU")) {
                    motor.descargar()
                }
                .buttonStyle(EstiloBotonConsola(tono: .principal))
            case .descargando(let fraccion):
                ProgressView(value: fraccion)
                    .tint(tema.acento)
                HStack(spacing: 10) {
                    Text(a.t("Descargando QEMU… \(Int(fraccion * 100)) %", "Downloading QEMU… \(Int(fraccion * 100))%"))
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(tema.texto)
                    Spacer(minLength: 8)
                    Button(a.t("Cancelar", "Cancel")) {
                        motor.cancelarDescarga()
                    }
                    .buttonStyle(EstiloBotonConsola(tono: .normal))
                }
            case .instalando:
                ProgressView()
                    .controlSize(.small)
                Text(a.t("Revisando la descarga…", "Checking the download…"))
                    .font(.system(size: 13))
                    .foregroundStyle(tema.textoSuave)
            case .falla(let mensaje):
                Text(mensaje)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(tema.peligro)
                    .fixedSize(horizontal: false, vertical: true)
                Button(a.t("Intentar otra vez", "Try again")) {
                    motor.descargar()
                }
                .buttonStyle(EstiloBotonConsola(tono: .normal))
            case .noDisponible:
                Text(MotorQEMU.existeEnEstaMac
                     ? a.t("Esta copia de la app no trae los datos del paquete QEMU (se compiló a mano). Las que publica GitHub sí.",
                           "This copy of the app doesn't carry the QEMU package details (it was built by hand). The ones GitHub publishes do.")
                     : a.t("Por ahora, Windows funciona en Mac con Intel.", "For now, Windows works on Intel Macs."))
                    .font(.system(size: 13))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var textoTamano: String {
        let tamano = motor.textoTamano
        return tamano.isEmpty ? ajustes.t("unas decenas de MB", "a few dozen MB") : tamano
    }
}

/// Lo que trae (y lo que no) una cápsula de Windows con QEMU, para que nadie lo descubra a la mala.
struct NotaWindows: View {
    @EnvironmentObject var ajustes: Ajustes

    var body: some View {
        let a = ajustes
        Text(a.t("Windows 11 usa aquí lo que trae de fábrica: disco NVMe, red, sonido, USB y un TPM 2.0. Para cambiar la resolución desde Windows, instala dentro los controladores virtio (virtio-win). Todavía no hay carpeta compartida, esclusa ni portapapeles.",
                 "Windows 11 uses what it ships with here: NVMe disk, network, sound, USB and a TPM 2.0. To change the resolution from Windows, install the virtio drivers (virtio-win) inside it. There's no shared folder, airlock or clipboard yet."))
            .font(.system(size: 12))
            .foregroundStyle(ajustes.tema.textoSuave)
            .fixedSize(horizontal: false, vertical: true)
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.22)))
    }
}

// MARK: - En órbita con QEMU

/// La barra de mandos mientras la cápsula corre en la ventana de QEMU.
struct MandosMotorQEMU: View {
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject var control: ControladorCapsula
    @ObservedObject private var motor = MotorQEMU.compartido

    var body: some View {
        let a = ajustes
        let id = control.config.id
        Button(a.t("Ver ventana", "Show window")) {
            motor.traerAlFrente(id)
        }
        .buttonStyle(EstiloBotonConsola(tono: .principal, ancho: 180))
        Button(motor.apagando(id) ? a.t("Apagando…", "Shutting down…") : a.t("Apagar", "Shut down")) {
            motor.apagar(id)
        }
        .buttonStyle(EstiloBotonConsola(tono: .normal))
        .disabled(motor.apagando(id) || motor.inicio(id) == nil)
        .help(a.t("Le pide a Windows que se apague solo, como el botón de encendido de una PC.",
                  "Asks Windows to shut itself down, like a PC's power button."))
        Button(a.t("Registro", "Log")) {
            motor.mostrarRegistro(id)
        }
        .buttonStyle(EstiloBotonConsola(tono: .normal))
        Spacer(minLength: 10)
        BotonAbortar(titulo: a.t("Abortar", "Abort")) {
            motor.forzar(id)
        }
    }
}

/// Lo que ocupa el lugar de la lista de prevuelo mientras Windows corre en la ventana de QEMU.
struct TarjetaMotorQEMU: View {
    @EnvironmentObject var ajustes: Ajustes
    @ObservedObject var control: ControladorCapsula
    @ObservedObject private var motor = MotorQEMU.compartido

    var body: some View {
        let a = ajustes
        let tema = a.tema
        let id = control.config.id
        VStack(alignment: .leading, spacing: 18) {
            Rotulo(texto: a.t("En órbita · QEMU", "In orbit · QEMU"))
            HStack(alignment: .center, spacing: 20) {
                ParcheMision(nombre: control.config.nombre, tamano: 132)
                VStack(alignment: .leading, spacing: 10) {
                    Text(a.t("Windows corre en su propia ventana", "Windows is running in its own window"))
                        .font(tema.titulo(28))
                        .foregroundStyle(tema.texto)
                        .fixedSize(horizontal: false, vertical: true)
                    TiempoMision(inicio: motor.inicio(id))
                }
            }
            Text(a.t("Haz clic en la ventana de QEMU para escribir en Windows; el puntero entra y sale solo. Para apagar, usa Inicio → Apagar en Windows o el botón Apagar de aquí. Cerrar la ventana de QEMU es como desenchufar la PC.",
                     "Click the QEMU window to type into Windows; the pointer moves in and out on its own. To shut down, use Start → Shut down in Windows or the Shut down button here. Closing the QEMU window is like unplugging the PC."))
                .font(.system(size: 14))
                .foregroundStyle(tema.textoSuave)
                .fixedSize(horizontal: false, vertical: true)
            if control.config.rutaISO != nil {
                Text(a.t("Si la ventana dice «Press any key to boot from CD or DVD», haz clic en ella y aprieta una tecla. Cuando Windows termine de instalarse, apágalo y quita la ISO.",
                         "If the window says “Press any key to boot from CD or DVD”, click it and press a key. When Windows finishes installing, shut it down and remove the ISO."))
                    .font(.system(size: 13))
                    .foregroundStyle(tema.textoSuave)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.22)))
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .panelConsola()
    }
}
