<p align="center"><img src="herramientas/icono-1024.png" width="180" alt="Ícono de Andromeda Capsule: parche bordado con una cápsula espacial sobre una placa de consola"></p>

# Andromeda Capsule

Máquinas virtuales para Mac, Windows y Linux, con la estética de una sala de control de 1969. Cada máquina es una **cápsula**: un Linux completo con su propio disco y su propia pantalla.

**Versión 1.15** · [Descargas](https://github.com/andrefgv97/andromeda-capsule/releases/latest)

| Tu computadora | Archivo |
|---|---|
| Mac con macOS 14 o más nuevo, Apple Silicon o Intel | `Andromeda-Capsule-mac.zip` |
| PC con Windows 10 u 11, de 64 bits (x64) | `Andromeda-Capsule-Windows.exe` |
| PC con Linux de 64 bits (x86_64), cualquier distribución | `Andromeda-Capsule-Linux.AppImage` |
| Ubuntu, Debian, Linux Mint | `Andromeda-Capsule-Linux.deb` |
| Fedora, openSUSE | `Andromeda-Capsule-Linux.rpm` |

Son dos apps hermanas con la misma sala de control: la de Mac es nativa (Swift, sobre el hipervisor de Apple) y su código está en `Fuentes/`; la de Windows y Linux usa QEMU con el hipervisor de cada sistema y está en `escritorio/`. Lo que sigue es de la app de Mac, y más abajo está [la de Windows y Linux](#en-windows-y-en-linux).

## Lo que trae (Mac)

- **Se actualiza sola:** descarga, revisa e instala las versiones nuevas de Releases sin reinstalar a mano.
- **Windows 11 (macOS 15 o más nuevo):** cápsulas de Windows que corren con [QEMU](https://www.qemu.org) en su propia ventana (con nombre e ícono propios en el Dock), con UEFI compatible con Arranque seguro y TPM 2.0, portapapeles de texto y una carpeta de la Mac por la red. En Mac con Intel, Windows para PC (x64); en Apple Silicon, **Windows 11 para ARM (experimental)**. QEMU se descarga la primera vez que se usa, y los controladores virtio-win con un botón.
- **Motor GPU (experimental, Mac con Apple Silicon y macOS 15 o más nuevo):** arranca una cápsula con [libkrun](https://github.com/containers/libkrun) en vez del hipervisor de Apple, en su propia ventana, con una tarjeta de video virtual que puede llevar los gráficos 3D de Linux (Vulkan, con Venus) a la GPU de la Mac, red, portapapeles, carpeta compartida y esclusa.
- **Cápsulas Linux** con arranque EFI desde una ISO, disco disperso (crece conforme lo llenas), red, sonido, portapapeles compartido y carpeta compartida.
- **Andromeda Linux con un botón:** la app descarga la última versión de [Andromeda Linux](https://github.com/andrefgv97/andromeda-linux) para tu Mac (x86_64 o aarch64), en partes, la revisa y la conecta a la cápsula.
- **Cápsulas en discos externos:** al crear una cápsula eliges dónde se guarda (por ejemplo, un SSD externo) y corre desde ahí sin ocupar espacio en tu Mac. Si el disco no está conectado, la cápsula aparece como «Disco desconectado» hasta que lo conectes.
- **Esclusa de carga:** arrastra archivos del Finder sobre la pantalla de la cápsula y aparecen dentro de Linux; lo que Linux guarda en su carpeta Esclusa llega a una bandeja de la app, lista para arrastrarla al Finder. Con Windows, la esclusa es la carpeta Esclusa de la carpeta compartida (`Z:\Esclusa`).
- **Touch Bar con F1–F12:** en una MacBook con Touch Bar, mientras escribes en Linux, la Touch Bar muestra las teclas de función y las manda a Linux.
- **Pantalla completa:** con la cápsula en órbita, Linux ocupa toda la pantalla de la Mac, sin la consola alrededor. Se sale llevando el cursor al borde de arriba.
- **Medidor de oxígeno (RAM):** usa el globo de memoria de virtio. La aguja marca cuánta RAM le prestas a la cápsula; lo que baje regresa a tu Mac.
- **Válvula automática:** cuando macOS reporta presión de memoria, la cápsula devuelve una cuarta parte de su RAM (presión alta) o la mitad (presión crítica). Nunca baja de 1 GB.
- **Suspender y continuar** (Linux en Mac con Apple Silicon; Windows con disco SATA, también en Intel): guarda la memoria de la cápsula en disco y la apaga; al lanzarla, sigue donde estaba.
- **Instantáneas:** copias del disco con la cápsula apagada. En APFS son clones: instantáneas y sin espacio extra hasta que algo cambia.
- **Duplicar, exportar e importar** cápsulas (las de duplicar son clones de APFS, al instante).
- **Consola de mando:** panel de anunciadores, tiempo de misión (T+), cuenta regresiva al lanzar, palancas, y ABORTAR bajo una tapa protectora para no cortar la corriente por accidente.
- **Siete temas** con fondo animado que se puede apagar y paneles con transparencia ajustable: Sala de control 1969, Nebulosa Andromeda, Lluvia de código, Steampunk, Sakura, Kintsugi y Vaporwave.
- **Español e inglés** y tonos Quindar (los pitidos de las transmisiones del Apollo).

## Descargar la app ya compilada

En **Releases** está `Andromeda-Capsule-mac.zip`, compilada en un Mac de GitHub para Apple Silicon e Intel. Como no está notarizada por Apple, la primera vez macOS pide permiso: **Ajustes del Sistema → Privacidad y seguridad → Abrir de todos modos**.

Cada cambio en `main` se compila solo con GitHub Actions (`.github/workflows/compilar-mac.yml`) y el registro de la última compilación queda en la rama `registro-compilacion`. En paralelo, otro Mac de GitHub abre la app y la hace recorrer todos los temas (`herramientas/prueba-temas.sh`): si se cierra sola, la versión no se publica. El resultado y una captura de cada pantalla quedan en la rama `registro-prueba`. Para publicar una versión nueva, sube el número de `CFBundleShortVersionString` en `Recursos/Info.plist` (por ejemplo, a 1.3): al compilar `main`, la app se publica sola en Releases.

## Actualizaciones

Desde la 1.2, la app se actualiza sola. Al abrirla y cada seis horas busca la última versión en Releases; si hay una más nueva, la descarga, comprueba su huella SHA-256 con la que publica GitHub, revisa que sea Andromeda Capsule con la versión anunciada y que su firma esté intacta, y la instala cuando cierras la app. **Reiniciar y actualizar** la instala al momento (con las cápsulas apagadas o suspendidas). Se controla en **Cabina → Actualizar sola** y en **Andromeda Capsule → Buscar actualizaciones…**.

- No hace falta configurar nada: el repositorio es público y GitHub entrega las versiones sin cuenta ni llave. Si algún día volviera a ser privado, la app avisaría que no encuentra las versiones.
- La app tiene que estar en una carpeta donde puedas escribir, como Aplicaciones. Si macOS no deja cambiarla, activa Andromeda Capsule en **Ajustes del Sistema → Privacidad y seguridad → Gestión de apps**.
- Como la app no lleva una firma de Apple, macOS puede volver a pedir algunos permisos después de actualizarse, como el acceso a un disco externo.

**Arranque seguro.** Si la app se cierra sola al abrir o justo después de elegir un tema (por ejemplo, por un tema que falla al dibujarse), la siguiente vez arranca con el tema Sala de control y sin dibujo de fondo, y lo avisa en la barra lateral. Para forzarlo a mano desde la Terminal: `defaults write com.andromedaphantom.capsule tema sala`.

## Compilar en tu Mac (sin Xcode)

Solo necesitas las herramientas de línea de comandos de Apple:

```bash
xcode-select --install          # si aún no las tienes
cd andromeda-capsule
./construir.sh --instalar       # compila, firma, copia a Aplicaciones y abre la app
```

Otras opciones:

- `./construir.sh`: compila y deja la app en `build/` sin instalarla.
- `./construir.sh --universal`: una sola app que corre en Mac con Apple Silicon y con Intel.
- En una Mac con Apple Silicon, `motor/construir-libkrun.sh`, `motor/construir-gvproxy.sh` y luego `motor/construir-motor.sh` compilan el motor GPU; desde entonces `./construir.sh` lo mete en la app. Necesita Homebrew y rustup (y Go, que el guion de gvproxy instala con Homebrew).

El script firma la app en tu Mac con el permiso `com.apple.security.virtualization`. No hace falta cuenta de desarrollador para usarla en tu propio Mac.

## Primer vuelo

1. **Consigue una ISO.** En Mac con Apple Silicon, ARM64 (aarch64). En Mac con Intel, x86_64 (amd64). Ubuntu Desktop y Fedora Workstation funcionan bien. O deja que la app descargue **Andromeda Linux** (abajo).
2. **Nueva cápsula:** nombre, procesadores, RAM, disco e ISO. El tamaño del disco se escribe en GB, con la cantidad exacta. En un Mac Intel la app cuenta hilos y núcleos por separado (por ejemplo, 12 hilos y 6 núcleos): conviene no pasar de los núcleos.
3. **Lanzar:** instala Linux como en cualquier PC. Haz clic dentro de la pantalla para escribir en ella. Si se queda quieto al arrancar, [pulsa Entrar](#si-linux-se-queda-quieto-al-arrancar).
4. **Quita la ISO** cuando termine la instalación, para que arranque desde su disco.
5. **Carpeta compartida** (opcional). Elige una carpeta concreta: si compartes todo el disco o toda tu carpeta personal, la app te avisa, porque Linux podría cambiar o borrar tus archivos. Dentro de Linux:
   ```bash
   sudo mkdir -p /mnt/compartida && sudo mount -t virtiofs compartida /mnt/compartida
   ```
6. **Portapapeles:** necesita `spice-vdagent`. Ubuntu Desktop ya lo trae; en Fedora: `sudo dnf install spice-vdagent`.
7. **Esclusa de carga** (arrastrar archivos). Una sola vez, dentro de Linux:
   ```bash
   sudo mkdir -p /mnt/esclusa; grep -q '^esclusa ' /etc/fstab || echo 'esclusa /mnt/esclusa virtiofs defaults,nofail 0 0' | sudo tee -a /etc/fstab; sudo mount /mnt/esclusa; ln -sfn /mnt/esclusa ~/Esclusa
   ```
   Desde entonces la carpeta **Esclusa** de tu carpeta personal de Linux queda conectada en cada arranque.

## Descargar Andromeda Linux

En la lista de prevuelo de una cápsula Linux sin ISO (o en el formulario, en la fila ISO), **Descargar Andromeda Linux** baja la última versión publicada en [andrefgv97/andromeda-linux](https://github.com/andrefgv97/andromeda-linux/releases) para la arquitectura de tu Mac y la conecta sola a la cápsula. Si ya está en tu Mac, **Usar Andromeda Linux** la conecta sin bajarla otra vez.

- La ISO pesa varios GB y GitHub Releases solo acepta archivos de menos de 2 GiB, así que se publica en partes, con un manifiesto (`andromeda-linux-<versión>-<arquitectura>.json`) que da el tamaño y la huella SHA-256 de cada parte y de la ISO entera.
- La app pregunta a GitHub por la última versión, baja las partes una tras otra, revisa cada una al pegarla a las anteriores y revisa la ISO completa antes de usarla.
- Si se corta la descarga, vuelve a pulsar **Descargar Andromeda Linux**. La app verifica por SHA-256 cada parte completa desde el principio y conserva todas las consecutivas que pasen la revisión. Si encuentra una parte incompleta o dañada, recorta el archivo desde ese punto y vuelve a pedir esa parte.
- Después de recortar, comprueba que quepan los datos pendientes, la mayor de las partes que faltan como archivo temporal y 512 MiB de margen. Si ya se guardaron todas las partes, pasa directamente a la revisión final.
- Las ISOs quedan en `~/Library/Application Support/Andromeda Capsule/ISOs/`. Al bajar una versión nueva, se borran las anteriores que ninguna cápsula use.

### Probar la reanudación sin descargar una ISO

En una Mac con las herramientas de línea de comandos de Apple, ejecuta `./herramientas/prueba-descarga.sh` desde la raíz del repositorio. Usa una carpeta temporal y una ISO de 15 bytes dividida en partes de 7, 5 y 3 bytes. Prueba cada punto de corte, partes dañadas, bytes de más, el umbral de espacio libre y un error de disco lleno durante la escritura. Comprueba el contenido y la huella SHA-256 al reanudar y al completar la ISO. GitHub ejecuta la misma prueba antes de publicar la app.

## Motor GPU (experimental)

En una Mac con Apple Silicon y macOS 15 o más nuevo, la barra de mandos de una cápsula en tierra tiene **Lanzar con GPU**. Arranca la cápsula con libkrun (sobre Hypervisor.framework) en lugar de Virtualization.framework y la abre en su propia ventana. Linux recibe una tarjeta virtio-gpu que, con Venus, manda sus llamadas de Vulkan a virglrenderer, MoltenVK y Metal: la GPU de la Mac. Es la misma idea que usa Podman (krunkit) y [steamac](https://github.com/fxgl/steamac).

**Antes de la primera vez**, con Linux ya instalado, lánzalo con el motor normal y pega en su Terminal el comando de **Preparar Linux** (en la misma barra). Con el motor GPU el disco se conecta por virtio-mmio en vez de PCI, y el comando hace que el arranque de Linux incluya ese controlador:

```bash
if command -v dracut > /dev/null; then echo 'hostonly="no"' | sudo tee /etc/dracut.conf.d/andromeda-gpu.conf && sudo dracut --force --regenerate-all; else echo virtio_mmio | sudo tee -a /etc/initramfs-tools/modules && sudo update-initramfs -u -k all; fi
```

Lo que hay en esta primera etapa: arranque EFI desde el disco de la cápsula, la pantalla de Linux en una ventana (con pantalla completa), el teclado completo (también ⌘) y el puntero como tableta, sin capturarlo. Linux se apaga desde su menú, con **Apagar** en la consola o cerrando la ventana; si no responde, la ventana ofrece forzarlo y la consola tiene ABORTAR. Un reinicio de Linux vuelve a lanzar el motor solo. Lo que dice el motor queda en `~/Library/Logs/Andromeda Capsule/`.

**Red, carpeta compartida y esclusa:** el motor arranca su propio [gvproxy](https://github.com/containers/gvisor-tap-vsock) (v0.8.9, el de Podman), que le da a Linux DHCP, DNS y salida a internet por la red de la Mac; libkrun le habla por un socket unixgram en modo vfkit. La carpeta compartida y la esclusa van por virtiofs con las mismas etiquetas que con el motor de Apple (`compartida` y `esclusa`), así que lo que Linux ya monta sirve con los dos motores. Lo que sueltas sobre la ventana del motor se copia a la esclusa. Si el motor se cierra de golpe, la app cierra el gvproxy que quedó solo.

**Portapapeles (1.10):** el motor agrega un virtio-console con un puerto `com.redhat.spice.0` (`krun_add_virtio_console_multiport` y `krun_add_console_port_inout`, unido a dos tubos) y habla ahí el protocolo del agente SPICE, como el `qemu-vdagent` de QEMU: anuncia el portapapeles por demanda (sin selecciones ni números de serie), pide el texto en cuanto Linux copia algo y le avisa a Linux cuando cambia el portapapeles de la Mac. En Linux lo atiende el mismo spice-vdagent que con el motor de Apple.

**Aceleración 3D (1.11):** del lado de la Mac todo está listo (virglrenderer con Venus y MoltenVK). Dentro de Linux hace falta un Mesa con el arreglo para libkrun; en Fedora, **Preparar Linux** da el comando, el mismo que usan Podman y Lima con krunkit:

```bash
sudo dnf install -y dnf-plugins-core dnf-plugin-versionlock llvm18-libs mesa-vulkan-drivers vulkan-tools && sudo dnf copr enable -y slp/mesa-libkrun-vulkan && V=$(dnf repoquery -q --available --repoid=copr:copr.fedorainfracloud.org:slp:mesa-libkrun-vulkan --latest-limit=1 --qf '%{evr}' mesa-vulkan-drivers) && sudo dnf downgrade -y "mesa-vulkan-drivers-$V" && sudo dnf versionlock add "mesa-vulkan-drivers-$V"
```

Con `vulkaninfo --summary` debe aparecer «Virtio-GPU Venus» con la GPU de la Mac. El escritorio sigue con su dibujo de siempre: la aceleración es para lo que usa Vulkan (juegos con DXVK, llama.cpp…).

Lo que falta: sonido (el virtio-snd de libkrun solo tiene salida a PipeWire, que no existe en macOS: haría falta escribirle una salida a CoreAudio) y que el escritorio también use la GPU. Mientras una cápsula corre con un motor, el otro no puede abrir su disco: los dos lo tienen bajo un candado (`motor.candado`, dentro de la cápsula).

El motor es una app aparte dentro de la principal (`Contents/Helpers/Motor GPU.app`, firmada con el permiso `com.apple.security.hypervisor`). `motor/construir-libkrun.sh` compila libkrun 1.19.8 y junta sus bibliotecas (virglrenderer, libepoxy, MoltenVK) y el firmware EFI de krunkit; `motor/construir-gvproxy.sh` compila gvproxy (Go, sin cgo) con las licencias de sus módulos; `motor/construir-motor.sh` compila el motor, mete gvproxy en `Contents/MacOS` y comprueba que todo cargue, que gvproxy abra su socket y que libkrun acepte la red y las dos carpetas. Las licencias de cada pieza van dentro del motor, en `Resources/LICENCIAS` y `Resources/AVISOS.txt`.

## Windows 11 (Mac con Intel)

En una Mac con Intel y macOS 15 Sequoia o más nuevo, al crear una cápsula aparece **Sistema: Linux / Windows 11**. Una cápsula de Windows corre con QEMU (acelerado con Hypervisor.framework) en su propia ventana, no con el motor de Apple, que solo arranca Linux.

1. Descarga de Microsoft la [ISO de Windows 11](https://www.microsoft.com/software-download/windows11) para dispositivos x64.
2. Crea la cápsula con **Windows 11**: la app sugiere 2–4 procesadores, 8 GB de RAM y un disco de 128 GB (Windows pide al menos 4 GB y 64 GB). Conecta la ISO.
3. La primera vez, la lista de prevuelo ofrece **Descargar QEMU**: se baja una sola vez de Releases (`Andromeda-Capsule-QEMU-x86_64.zip`), se revisa contra la huella SHA-256 que trae la app y se guarda en `~/Library/Application Support/Andromeda Capsule/Motores/`.
4. Pulsa **Lanzar**. Si el disco está vacío, la app aprieta la tecla de «Press any key to boot from CD or DVD». Instala Windows como en cualquier PC y, al terminar, quita la ISO.

Lo que ve Windows, todo con sus propios controladores: disco NVMe (o SATA, en las cápsulas que se suspenden), red Intel e1000e, sonido HDA, USB 3 con tableta (el puntero entra y sale sin capturarse), video virtio-vga con la resolución elegida y un TPM 2.0 de [swtpm](https://github.com/stefanberger/swtpm). El firmware es el OVMF de Debian 12, compatible con Arranque seguro (sin llaves cargadas); el de Debian 13 ya no lo es, y con él el instalador de Windows 11 no deja seguir. **Apagar** manda el botón de encendido por QMP; ABORTAR cierra QEMU.

**Controladores:** en la lista de prevuelo, **Descargar controladores** baja el ISO de [virtio-win](https://github.com/virtio-win/virtio-win-pkg-scripts) de Fedora (la versión fijada en `qemu/virtio-win.txt`; la compilación mide su tamaño y su SHA-256 con `qemu/medir-virtio-win.py` y los anota en la app) y lo conecta como un segundo CD. Dentro de Windows, ejecuta `virtio-win-guest-tools` desde esa unidad para poder cambiar la resolución y compartir el portapapeles.

**Dock y Touch Bar:** QEMU va dentro de `Windows.app` (identificador `com.andromedaphantom.capsule.windows`, ícono en `qemu/Windows.icns`). En una MacBook con Touch Bar, el interruptor «F1–F12 en la Touch Bar mientras usas Windows» escribe ese identificador en el ajuste de macOS «Teclas de función» (`com.apple.touchbar.agent`, `PresentationModePerApp`) y reinicia el agente de la Touch Bar.

**Portapapeles:** con «Copiar y pegar texto entre Mac y Windows» (Integración), QEMU agrega su agente `qemu-vdagent` en un puerto virtio-serial `com.redhat.spice.0`; dentro de Windows lo atiende el agente SPICE que instala `virtio-win-guest-tools`. Pasa texto en los dos sentidos. El paquete QEMU se compila con los encabezados de spice-protocol (sin el servidor SPICE).

**Carpeta compartida:** QEMU no tiene carpetas compartidas que Windows entienda sin programas extra, así que va por la red. En la red de QEMU la Mac es `10.0.2.2`; con «Compartir archivos» de macOS encendido (SMB), la carpeta agregada en Ajustes → Compartir y tu cuenta marcada en «Compartir archivos de Windows», en Windows basta con:

```
net use Z: "\\10.0.2.2\<carpeta>" /user:<tu usuario de la Mac> /persistent:yes
```

La lista de prevuelo revisa si «Compartir archivos» está encendido (si la Mac contesta en su puerto 445) y te da el comando ya escrito. Ojo: «Compartir archivos» también deja ver la carpeta a las computadoras de tu red que tengan tu contraseña.

**Suspender (1.9):** QEMU guarda la memoria de Windows con una migración a un archivo (`stop` + `migrate` por QMP, al canal `file` `estado-qemu.bin` del paquete) y la carga en otro QEMU que arranca con `-incoming defer` (`migrate-incoming` y `cont`, porque se guardó detenida). QEMU no guarda el estado de un disco NVMe ni de una CPU con TSC invariante, así que las cápsulas que se suspenden usan disco SATA (`ide-hd` en el AHCI de q35, con `rotation_rate=1` para que Windows lo trate como SSD) y `-cpu host,-invtsc`. Se elige al crear la cápsula («Poder suspender Windows»): Windows no arranca si su disco cambia de tipo. El tipo de máquina va fijo (`pc-q35-10.2`) para que una memoria guardada se pueda cargar aunque cambie QEMU. La compilación prueba el ciclo completo con el emulador (`qemu/probar-suspender.py`).

**Esclusa (1.13):** Windows solo ve la Mac por la red, así que su esclusa es la carpeta `Esclusa` dentro de la carpeta compartida (en Windows, `Z:\Esclusa`). Lo que sueltas en la bandeja **Esclusa de carga** (en la lista de prevuelo o con Windows en órbita) se copia ahí; lo que Windows guarda ahí aparece en la bandeja, listo para arrastrarlo al Finder. La ventana de QEMU no recibe archivos: se sueltan en la bandeja. Sin carpeta compartida no hay esclusa.

El paquete se arma en GitHub con `qemu/construir-qemu.sh`: compila QEMU 10.2.1 solo para x86_64 con HVF y Cocoa, junta sus bibliotecas de Homebrew, firma `qemu-system-x86_64` con el permiso `com.apple.security.hypervisor` y arranca OVMF en una prueba. Las licencias van en `LICENCIAS/` y `FUENTES.txt` dice de dónde sale el código de cada pieza. Desde la 1.15 se parte de ese paquete ya compilado y solo se le cambia el firmware (`qemu/cambiar-firmware.sh`), porque Homebrew ya no da programas hechos para Intel.

## Windows 11 para ARM (Apple Silicon, experimental)

En una Mac con Apple Silicon y macOS 15 o más nuevo, **Sistema: Windows 11** crea una cápsula de Windows 11 para ARM. Corre con su propio QEMU (`qemu-system-aarch64`, máquina `virt` acelerada con Hypervisor.framework), que la app descarga la primera vez de Releases (`Andromeda-Capsule-QEMU-arm64.zip`) y revisa contra la huella SHA-256 que trae dentro.

1. Descarga de Microsoft la [ISO de Windows 11 para Arm64](https://www.microsoft.com/software-download/windows11arm64) y conéctala.
2. En la lista de prevuelo, **Descargar controladores** (virtio-win): la red de Windows para ARM los necesita desde la instalación.
3. Lanza la cápsula e instala Windows. En «Conectémonos a una red», **Instalar controlador** → la unidad virtio-win → `NetKVM\w11\ARM64`.

Lo que ve Windows: disco NVMe, teclado, tableta y sonido USB (los reconoce sin controladores), la pantalla del firmware (`ramfb`), la red virtio (con NetKVM) y un TPM 2.0 (`tpm-tis-device`). El firmware es el AAVMF de Debian (`qemu-efi-aarch64`), compatible con Arranque seguro (sin llaves cargadas). La tarjeta de red USB de QEMU no sirve aquí: Windows para ARM no trae su controlador RNDIS.

Lo que falta o cambia respecto a Intel:

- **Resolución:** Windows usa la pantalla del firmware, a baja resolución, y la resolución de los ajustes no se aplica. Para subirla, pulsa **Esc** al arrancar y ve a **Device Manager → OVMF Platform Configuration**; se guarda en las variables UEFI de la cápsula.
- **Copiar y pegar:** QEMU ofrece el mismo canal (`qemu-vdagent`), pero dentro de Windows hace falta un agente SPICE para ARM64, y virtio-win solo trae el de x64.
- **Suspender** todavía no: QEMU no guarda el estado de un disco NVMe, y las cápsulas de ARM usan NVMe.
- Sin aceleración 3D, como en Intel.
- La carpeta compartida y la esclusa van por la red, igual que en Intel (`\\10.0.2.2\<carpeta>`).
- Una cápsula de Windows para ARM no arranca en una Mac con Intel, y una de Windows x64 no arranca en Apple Silicon: la app lo avisa.

El paquete se arma en un Mac con Apple Silicon de GitHub con `qemu/construir-qemu-arm.sh`: QEMU 10.2.1 solo para aarch64 con HVF y Cocoa, swtpm, el AAVMF de Debian (sacado del `.deb` y comprobado con el índice de Debian) y sus bibliotecas de Homebrew, firmado y probado con el emulador (los Mac de GitHub no tienen hipervisor). Su registro queda en la rama `registro-qemu-arm`.

## Elegir el motor de cada cápsula

En una Mac con Apple Silicon, **Editar ajustes → Motor** tiene **Apple** o **GPU · experimental**. Con GPU, **Lanzar** y ⌘↩ arrancan la cápsula con el motor GPU, y la barra de mandos ofrece **Motor normal** para lanzarla esa vez con el de Apple. Una cápsula suspendida siempre continúa con el de Apple.

## Pantalla completa

Con la cápsula en órbita, pulsa **Pantalla completa** en la barra de mandos, el botón verde de la ventana o ⌃⌘F: Linux ocupa toda la pantalla y la consola se quita de alrededor.

- **Para salir:** lleva el cursor al borde de arriba. Aparecen la barra de menús de macOS y una barra de la app con **Salir de pantalla completa**. ⌃⌘F también sale, salvo que la cápsula tenga encendido «Mandar a Linux los atajos del sistema».
- **Resolución:** Linux cambia de resolución para llenar la pantalla. Si se ve diminuto o va lento (en una pantalla Retina son muchos píxeles para dibujarlos con el procesador), apaga **Ajustar la resolución al tamaño de la ventana** en **Editar ajustes → Pantalla**: Linux se queda con la resolución elegida y la app la amplía.
- Si la cápsula se apaga estando a pantalla completa, la ventana vuelve sola a su tamaño.

## Esclusa de carga: arrastrar archivos entre la Mac y Linux

Cada cápsula tiene una carpeta que ven los dos sistemas a la vez (va dentro de su paquete, en `esclusa/`).

- **De la Mac a Linux:** suelta archivos o carpetas del Finder sobre la pantalla de la cápsula, o sobre la bandeja **Esclusa de carga**. La app los copia a la esclusa y aparecen en Linux, en la carpeta Esclusa.
- **De Linux a la Mac:** en Linux, arrastra o guarda el archivo en la carpeta Esclusa. Aparece en la bandeja de la app; de ahí se arrastra al Finder, al escritorio o a otra app.
- Lo que no se puede: sacar un archivo arrastrándolo directo desde la ventana de Linux hasta el escritorio de la Mac. Para eso haría falta un programa ayudante dentro de Linux, como el que instala Parallels; el motor de Apple no lo trae.
- Se apaga por cápsula en **Lista de prevuelo → Integración**.
- **Con Windows (1.13):** la esclusa es la carpeta `Esclusa` de la carpeta compartida, que Windows ve por la red como `Z:\Esclusa`. Los archivos se sueltan en la bandeja (no en la ventana de QEMU).

## Dónde se guardan las cápsulas

`~/Library/Application Support/Andromeda Capsule/Capsulas/<id>.capsula/`

Cada paquete tiene `config.json`, `disco.img`, `nvram.bin`, el estado suspendido (si hay) y la carpeta `instantaneas/`. Las de Windows tienen además `efi-vars.fd` (las variables UEFI) y `tpm/` (el estado de su TPM).

Las cápsulas que guardas en otro disco viven en la carpeta que elijas, como `Nombre.capsula`, y la app guarda un enlace `<id>.enlace` en su carpeta para encontrarlas aunque el disco cambie de nombre. Conviene que el disco tenga formato **APFS**: así el disco virtual crece poco a poco y las instantáneas son clones. En exFAT o Mac OS Plus, el disco virtual ocupa todo su tamaño desde el principio; en FAT32 no cabe, porque no admite archivos de más de 4 GB, y los discos NTFS de Windows son de solo lectura en macOS.

**Importar cápsula…** pregunta si quieres usarla desde donde está o copiarla a tu Mac. Para mover una cápsula a otro disco: Exportar copia al disco nuevo, Importar cápsula… → Usarla desde ahí, y manda la original a la Papelera.

## Límites

- Windows 11 con QEMU: en Mac con Intel, Windows para PC (x64); en Apple Silicon, Windows 11 para ARM, experimental (sin resolución propia, sin portapapeles de fábrica y sin Suspender).
- Con el motor de Apple, gráficos 2D: el escritorio va fluido, pero no hay aceleración 3D para juegos. El motor GPU (experimental, Apple Silicon) es el camino para la aceleración 3D.
- Suspender Linux solo existe en Mac con Apple Silicon: macOS no permite guardar el estado de una máquina virtual en Mac con Intel. Tampoco está disponible con la ISO conectada. Windows (QEMU) se suspende en Intel si la cápsula tiene disco SATA.
- Una cápsula de Apple Silicon no arranca en un Mac Intel, y al revés.
- No desconectes el disco externo mientras su cápsula esté en órbita: macOS no deja expulsarlo, y si se desconecta de golpe, la cápsula se detiene.

## En Windows y en Linux

La app para PC hace lo mismo que la de Mac, con los mismos siete temas, en español y en inglés. Las cápsulas corren con [QEMU](https://www.qemu.org) 11.2, que viene dentro de la app, acelerado con el hipervisor del sistema: la **Plataforma del hipervisor de Windows** en Windows y **KVM** en Linux.

### Instalar

**Windows.** Abre `Andromeda-Capsule-Windows.exe`. Se instala solo para tu usuario, sin pedir permisos de administrador. Como el instalador no lleva una firma de pago, Windows muestra «Windows protegió su PC»: pulsa **Más información → Ejecutar de todas formas**. Si falta la Plataforma del hipervisor, la barra lateral lo dice y la activa con un botón (Windows pide permiso y hay que reiniciar).

**Linux.** El `.deb` y el `.rpm` se instalan como cualquier programa. El AppImage no se instala: márcalo como ejecutable (clic derecho → Propiedades) y ábrelo. Si tu usuario no puede usar KVM, la barra lateral da el comando que lo arregla.

En los dos hace falta que la virtualización del procesador (Intel VT-x o AMD-V) esté encendida en el BIOS o UEFI. Sin ella las cápsulas arrancan, pero muy lento.

La app busca versiones nuevas en Releases al abrir y cada seis horas. En Windows y con el AppImage, la baja y la instala sola al cerrarla; el `.deb` y el `.rpm` piden tu contraseña. Se apaga en **Cabina → Actualizar sola**.

### Si Linux se queda quieto al arrancar

Haz clic en la pantalla de la cápsula y pulsa Entrar. Fedora y las distribuciones que salen de ella, como Andromeda Linux, a veces se quedan esperando una tecla sin decirlo ([error 2439826 de Fedora](https://bugzilla.redhat.com/show_bug.cgi?id=2439826)): el programa que muestra el arranque (Plymouth) espera a que alguien teclee, y systemd espera a Plymouth. En las pruebas con Windows pasó en 15 de 534 arranques del instalador, y una tecla lo destrabó siempre.

### Lo que cambia respecto a la Mac

| | Windows | Linux |
|---|---|---|
| Cápsulas Linux | Sí | Sí |
| Cápsulas de Windows 11 | No | Experimental |
| Suspender y continuar | No | Sí |
| Válvula de oxígeno (devolver RAM) | No: el medidor marca la que usa la cápsula | Sí |
| Aceleración 3D | No | Experimental (VirGL) |
| Instantáneas, duplicar, exportar, importar, discos externos | Sí | Sí |

QEMU no sabe guardar la memoria de una cápsula ni devolver RAM con el hipervisor de Windows, y el TPM 2.0 que pide Windows 11 ([swtpm](https://github.com/stefanberger/swtpm)) no existe para Windows. Por eso faltan ahí.

### Archivos: la esclusa y la carpeta compartida

Suelta archivos sobre la pantalla de la cápsula, o elígelos desde la esclusa. Dentro de la cápsula no hay que instalar nada: la app abre un servidor pequeño y las dos carpetas aparecen en el navegador, en la dirección que muestra el panel de la esclusa (`http://10.0.2.2:…`). Ahí se descarga lo que mandaste y se sube lo que quieras sacar. También es WebDAV: Dolphin, el administrador de archivos de KDE, la abre como `webdav://10.0.2.2:…`.

El servidor escucha solo en tu computadora y solo le contesta al QEMU de esa cápsula: ni otros programas, ni otras cápsulas, ni las páginas del navegador pueden entrar.

### Copiar y pegar

Usa `spice-vdagent` dentro de la cápsula, como en la Mac. En KDE Plasma con Wayland (como en Andromeda Linux), ese agente pega lo que copias en tu computadora, pero no ve lo que copias en la cápsula. Para eso, el panel **Portapapeles** da un comando que se pega una sola vez en la terminal de la cápsula.

### Teclado y pantalla completa

La pantalla de la cápsula recibe todo lo que tecleas; **Ctrl + Alt**, solas, regresan el teclado a la app. A pantalla completa la cápsula recibe también Alt + Tab y la tecla Windows. Para salir, lleva el puntero al borde de arriba o deja Esc apretada.

### Windows 11 en una cápsula (Linux, experimental)

Elige **Windows 11** en «Sistema», conecta la [ISO para x64](https://www.microsoft.com/software-download/windows11) y lánzala: la cápsula trae UEFI, TPM 2.0, disco SATA, red Intel y sonido HDA, que Windows reconoce sin controladores extra. Para cambiar de resolución y compartir el portapapeles, conecta el disco [virtio-win](https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/stable-virtio/) y ejecuta `virtio-win-guest-tools` dentro de Windows.

### Traer cápsulas de la Mac

En la Mac, **Exportar copia…** y pasa la carpeta `.capsula` a la PC. Ahí, **Importar cápsula…** hace una copia con el disco convertido. Solo sirven las que se hicieron en una Mac con Intel.

### Dónde se guardan

En Windows, `%LOCALAPPDATA%\Andromeda Capsule\`; en Linux, `~/.local/share/andromeda-capsule/`. Cada cápsula es una carpeta con `config.json`, `disco.qcow2` (crece conforme lo llenas; las instantáneas van dentro), `efi-vars.fd` y su `esclusa/`. Desinstalar la app no las borra.

### Compilar

Con Node 24, en la carpeta `escritorio/`:

```bash
npm ci
npm run probar      # las pruebas
npm run abrir       # abre la app (necesita un motor en motor-listo/, abajo)
npm run empacar     # deja los instaladores en paquetes/
```

El motor se arma con `motor/construir-motor-linux.sh` (dentro de un contenedor de Ubuntu 22.04) o `motor/construir-motor-windows.sh` (en MSYS2 UCRT64). Los dos bajan QEMU 11.2 y comprueban su huella, le ponen los parches de `motor/parches/` (la pantalla a 60 cuadros por segundo en vez de 30, sonido en computadoras sin micrófono y, en Windows, carpetas con letras de cualquier alfabeto y un teclado que no se queda mudo cuando Linux muda sus interrupciones de procesador), juntan sus bibliotecas y el OVMF de Debian, y dejan las licencias en `LICENCIAS/` y el origen de cada pieza en `FUENTES.txt`, dentro de la app.

GitHub (`.github/workflows/compilar-escritorio.yml`) empaca las dos apps, las instala en una computadora con Windows y en otra con Linux, y corre la prueba grande (`escritorio/pruebas/completa.mjs`): recorre los temas, descarga Andromeda Linux, la instala en una cápsula, la enciende y prueba el teclado, el portapapeles, los archivos y el sonido; en Linux, también el globo de RAM, suspender y la aceleración 3D. Si algo falla, la versión no se publica. El registro y las capturas quedan en las ramas `registro-escritorio-linux` y `registro-escritorio-windows`.

## Recursos

`herramientas/generar_recursos.py` vuelve a crear el ícono y los sonidos (necesita Pillow y numpy). Las letras del parche del ícono son de Anton (licencia SIL Open Font). Los tonos Quindar y el clic de las palancas se sintetizan en el script.

## Licencia

MIT: puedes usar, copiar, modificar y redistribuir el código, también con fines comerciales, siempre que conserves el aviso de copyright. Se ofrece sin garantía. El texto completo está en [LICENSE](LICENSE).

Lo de terceros conserva su licencia: QEMU (en conjunto, GPL 2.0) y las bibliotecas que lo acompañan, libkrun, gvproxy y MoltenVK (Apache 2.0), virglrenderer (MIT) y las letras (SIL Open Font y las que indica `escritorio/recursos/letras.txt`). Sus textos van en las carpetas `LICENCIAS` de cada motor. Los parches de `escritorio/motor/parches/` llevan la licencia de los archivos de QEMU que cambian.

---

## English

Virtual machines for Mac, Windows and Linux, styled as a 1969 mission control room. The Mac app is native Swift on Apple's Virtualization.framework: run `./construir.sh --instalar` (requires macOS 14+ and the Command Line Tools). The Windows and Linux app lives in `escritorio/` (Electron, TypeScript and a bundled QEMU 11.2 accelerated by the Windows Hypervisor Platform or KVM): `npm ci && npm run empacar`.

On Windows and Linux: Linux capsules from any UEFI x86_64 ISO, one-click download of Andromeda Linux, snapshots, duplicate/export/import (including capsules from Intel Macs), external disks, a cargo airlock and shared folder served over HTTP/WebDAV to that capsule only, text clipboard, full screen with system keys, and self-updating. Linux hosts add suspend/resume, returning RAM to the host, experimental VirGL 3D and experimental Windows 11 capsules (UEFI and TPM 2.0).

On the Mac: Windows 11 capsules on Intel Macs (QEMU with HVF in its own named window, UEFI with Secure Boot support and a TPM 2.0; QEMU downloads on first use, virtio-win drivers with one button, text clipboard via qemu-vdagent, a Mac folder over SMB, F1–F12 on the Touch Bar) and, experimentally, Windows 11 for Arm on Apple silicon (qemu-system-aarch64 with HVF, Debian's AAVMF, NVMe, USB input and sound, virtio-net with NetKVM, TPM 2.0), one-click download of Andromeda Linux (split ISO with per-part SHA-256 checks and resume), an experimental GPU engine on Apple silicon (libkrun with virtio-gpu and Venus in its own window, with gvproxy networking, clipboard, shared folder and airlock; selectable per capsule), one-click capsule duplication, EFI boot from an ISO, sparse disks, NAT networking, sound, shared clipboard and folder, a memory-balloon "oxygen gauge" with an automatic valve that hands RAM back to macOS under memory pressure, suspend/resume (Linux on Apple silicon; Windows capsules with a SATA disk on Intel too), APFS-clone snapshots, capsules stored on external disks, a cargo airlock to drag files between the Mac and Linux (and Windows, through the shared folder), self-updating from GitHub Releases, export/import, seven animated themes with adjustable panel transparency, and a Spanish/English interface.

**License:** the code in this repository is [MIT](LICENSE). Third-party components (QEMU, libkrun, gvproxy, MoltenVK, virglrenderer, fonts) keep their own licenses, and the QEMU patches follow the license of the files they change.
