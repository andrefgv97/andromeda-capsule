## Instalar

### Mac

1. Descarga **Andromeda-Capsule-mac.zip** (abajo, en Assets) y ábrelo.
2. Arrastra **Andromeda Capsule** a tu carpeta Aplicaciones.
3. La primera vez, macOS avisa que no puede comprobar la app porque no está notarizada por Apple. Ciérralo y ve a **Ajustes del Sistema → Privacidad y seguridad**; abajo aparece Andromeda Capsule con el botón **Abrir de todos modos**.

También puedes quitar el aviso desde la Terminal:

```bash
xattr -dr com.apple.quarantine "/Applications/Andromeda Capsule.app"
```

Funciona en Mac con Apple Silicon y con Intel, con macOS 14 Sonoma o más nuevo. En Mac con Intel está todo menos Suspender Linux, porque macOS solo permite guardar el estado de una máquina virtual en Apple Silicon (Windows con QEMU sí se suspende), y el motor GPU, que solo existe para Apple Silicon (con macOS 15 o más nuevo). Las cápsulas de Windows 11 necesitan macOS 15 Sequoia o más nuevo: en Mac con Intel, Windows para PC (x64); en Apple Silicon, Windows 11 para ARM (experimental).

**Andromeda-Capsule-QEMU-x86_64.zip** (Intel) y **Andromeda-Capsule-QEMU-arm64.zip** (Apple Silicon) no hay que bajarlos a mano: la app descarga el de tu Mac (y revisa su huella) la primera vez que lanzas una cápsula de Windows.

### Windows 10 u 11 (x64)

1. Descarga **Andromeda-Capsule-Windows.exe** y ábrelo.
2. Windows muestra «Windows protegió su PC», porque el instalador no lleva una firma de pago: pulsa **Más información → Ejecutar de todas formas**.
3. Si la barra lateral dice **Sin aceleración**, sigue lo que indica: normalmente falta activar una función de Windows (un botón lo hace) y reiniciar.

### Linux (x86_64)

- **Ubuntu, Debian y Linux Mint:** `Andromeda-Capsule-Linux.deb`. **Fedora y openSUSE:** `Andromeda-Capsule-Linux.rpm`.
- **Cualquier otra, o sin instalar nada:** `Andromeda-Capsule-Linux.AppImage`. Márcalo como ejecutable y ábrelo.

Los archivos `latest.yml`, `latest-linux.yml` y `.blockmap` son para que la app se actualice sola: no hay que bajarlos.

## Novedades de la 1.15

- **Andromeda Capsule ya corre en Windows y en Linux.** Es una app hermana de la de Mac: la misma sala de control, los mismos siete temas con fondo animado, en español y en inglés. Las cápsulas corren con QEMU 11.2, que viene dentro, sobre el hipervisor de Windows o sobre KVM.
- Trae cápsulas Linux desde cualquier ISO x86_64, **Descargar Andromeda Linux** con un botón, instantáneas, duplicar, exportar e importar, cápsulas en discos externos, esclusa de carga, carpeta compartida, copiar y pegar texto, sonido y pantalla completa. Se actualiza sola.
- **Los archivos ya no piden preparar nada dentro de la cápsula:** la esclusa y la carpeta compartida se abren en su navegador.
- **En Linux, además:** suspender y continuar, devolver RAM a la computadora (la válvula de oxígeno), aceleración 3D (experimental) y cápsulas de Windows 11 (experimental). En Windows todavía no se puede, por límites de QEMU en ese sistema.
- **Trae tus cápsulas de una Mac con Intel:** Exportar copia… en la Mac, Importar cápsula… en la PC.
- **Si Linux se queda quieto al arrancar, haz clic en su pantalla y pulsa Entrar.** Fedora y las distribuciones que salen de ella, como Andromeda Linux, a veces esperan una tecla sin decirlo. No es de la cápsula: es [un error conocido de Fedora](https://bugzilla.redhat.com/show_bug.cgi?id=2439826). Ya lo dice también el manual de vuelo.
- **Arreglo en Mac con Intel:** el instalador de Windows 11 podía decir que la PC no cumple los requisitos, porque el firmware que traía el paquete QEMU ya no admitía Arranque seguro. El paquete nuevo sí lo admite: la app te lo ofrece la próxima vez que abras una cápsula de Windows.

## Novedades de la 1.14.3

- **Reanudar Andromeda Linux.** Si Capsule se cierra mientras guarda una parte de la ISO, vuelve a pulsar **Descargar Andromeda Linux**. La app comprueba las partes anteriores con SHA-256 y continúa desde la primera que esté incompleta o dañada.
- Capsule calcula el espacio libre necesario después de recortar los datos que no puede aprovechar. Si el disco se llena al guardar una parte, puedes liberar espacio y volver a intentarlo sin perder las partes ya verificadas.

## Novedades de la 1.14.2

- En una cápsula que todavía no ha despegado, la fila **Disco** ya no dice que ocupa «cero KB».

## Novedades de la 1.14.1

- En **Editar ajustes**, la fila **Disco** ya no dice solo «se fija al crearla», que parecía decir que el disco deja de crecer. Ahora dice el máximo, lo que ocupa hoy y que crece conforme lo llenas (el máximo sigue eligiéndose al crearla).

## Novedades de la 1.14

- **Descargar Andromeda Linux.** En la lista de prevuelo de una cápsula Linux sin ISO (y en el formulario), **Descargar Andromeda Linux** baja la última versión para tu Mac (x86_64 en Intel, aarch64 en Apple Silicon) desde las versiones de [andromeda-linux](https://github.com/andrefgv97/andromeda-linux/releases), y al terminar la conecta sola a la cápsula.
- Se baja en partes (GitHub no acepta archivos de más de 2 GiB): cada parte se revisa con su SHA-256 al unirla, y la ISO entera otra vez al final. Si se corta, sigue desde la última parte completa. Antes de empezar revisa que haya espacio.
- Si ya la descargaste, **Usar Andromeda Linux** la conecta a otra cápsula sin bajarla de nuevo; cuando salga una versión nueva, la app lo dice.
- **Arreglo importante para Windows:** la revisión de las descargas (el paquete QEMU y los controladores virtio-win) fallaba siempre al llegar al final del archivo, así que en una Mac de verdad decía que la descarga «no pasó la revisión». Ya no.

## Novedades de la 1.13.1

- En macOS 26 y más nuevos, el parche de la misión tenía encima un cuadro negro (en la pantalla de bienvenida, en la lista de misiones y en el encabezado de cada cápsula). Ya no: los círculos del parche y del medidor de oxígeno se dibujan de otra forma.

## Novedades de la 1.13

- **Esclusa de carga con Windows.** Windows solo ve la Mac por la red, así que su esclusa es la carpeta **Esclusa** dentro de la carpeta compartida (en Windows, `Z:\Esclusa`). Suelta archivos en la bandeja **Esclusa de carga** (en la lista de prevuelo o con Windows en órbita) y aparecen ahí; lo que Windows guarde en esa carpeta llega a la bandeja, listo para arrastrarlo al Finder. Necesita la carpeta compartida de la 1.8.
- Con Windows para ARM, la sección Portapapeles en órbita ya no pide virtio-win-guest-tools (que es solo para x64).

## Novedades de la 1.12

- **Windows 11 para ARM en Mac con Apple Silicon (experimental).** Con macOS 15 o más nuevo, **Sistema: Windows 11** ya aparece también en Apple Silicon y crea una cápsula de Windows 11 para ARM, con su propio QEMU (la app lo descarga sola la primera vez) y la ISO Arm64 de Microsoft.
- Trae disco NVMe, teclado, tableta y sonido USB, TPM 2.0 y Arranque seguro disponible. La red necesita el controlador NetKVM para ARM64: descarga los controladores en la lista de prevuelo antes de instalar y, en «Conectémonos a una red», elige Instalar controlador → virtio-win → NetKVM → w11 → ARM64.
- Por ahora: la pantalla es la del firmware, a baja resolución (se sube con Esc al arrancar → Device Manager → OVMF Platform Configuration); copiar y pegar necesita un agente SPICE para ARM64 que virtio-win no trae; y no se puede suspender.

## Novedades de la 1.11

- **Aceleración 3D dentro de Linux con el motor GPU.** El motor ya lleva Vulkan (Venus) a la GPU de la Mac; ahora **Preparar Linux** trae los dos pasos que faltaban del lado de Linux, en Fedora: un comando que instala el Mesa con el arreglo para libkrun (el del COPR que usan Podman y Lima) y lo fija, y otro para comprobar que Linux ve «Virtio-GPU Venus» con la GPU de tu Mac. Sirve para juegos y programas con Vulkan; el escritorio sigue dibujándose igual.

## Novedades de la 1.10

- **Copiar y pegar con el motor GPU.** El texto que copias en la Mac se pega en Linux y al revés, también cuando la cápsula corre con el motor GPU. Usa el mismo spice-vdagent de Linux que el motor normal, así que si ya te funcionaba ahí, no hay que hacer nada más. Se enciende y apaga con «Copiar y pegar entre Mac y Linux», en Integración.
- El sonido sigue sin llegar con el motor GPU: libkrun solo sabe mandar el sonido a PipeWire, que no existe en macOS.

## Novedades de la 1.9

- **Suspender Windows.** En la consola de una cápsula de Windows en órbita, **Suspender** guarda su memoria en la cápsula y cierra su ventana; **Continuar misión** la carga y Windows sigue donde estaba. Funciona en la MacBook con Intel.
- QEMU solo sabe guardar la memoria con el disco **SATA** y sin el reloj TSC invariante. Por eso las cápsulas de Windows nuevas traen encendido **«Poder suspender Windows»** (al crearlas se puede elegir NVMe, más rápido, sin suspender). Las que ya tenías siguen con NVMe y no se pueden suspender: Windows no arranca si su disco cambia de tipo.
- Si cambias el hardware de una cápsula suspendida (procesadores, RAM, ISO, controladores, pantalla, sonido o portapapeles), la memoria guardada se descarta, como en Linux.

## Novedades de la 1.8.1

- En órbita, los textos de la consola de Windows y del motor GPU ya no corren bajo la barra de desplazamiento.
- Con «Compartir archivos» encendido, el primer paso de la carpeta compartida con Windows aparece hecho (✓).
- El motor GPU espera a que su red (gvproxy) se cierre sola al apagar Linux.

## Novedades de la 1.8

- **Copiar y pegar texto con Windows.** Con virtio-win-guest-tools instalado dentro de Windows (viene en el disco de controladores), el texto que copias en la Mac se pega en Windows y al revés. Se enciende en Integración; las cápsulas de Windows nuevas ya lo traen encendido. Por eso esta versión descarga un QEMU nuevo la próxima vez que lances Windows (unos 14 MB); el anterior se borra.
- **Carpeta compartida con Windows.** Elige una carpeta en la lista de prevuelo: Windows la conecta por la red, con «Compartir archivos» de macOS. La app te dice si está encendido, te lleva a Ajustes → Compartir y te da el comando que la conecta como la unidad Z: en Windows.
- **El motor GPU ya tiene red, carpeta compartida y esclusa.** Linux sale a internet por la red de la Mac (con gvproxy), ve la misma carpeta compartida y la misma esclusa que con el motor normal, y lo que sueltas sobre la ventana del motor llega a la esclusa. Todavía no tiene sonido ni portapapeles.

## Novedades de la 1.7

- **Controladores de Windows con un botón.** En la lista de prevuelo de una cápsula de Windows, **Descargar controladores** baja el disco de virtio-win de Fedora (una sola vez, revisado contra la huella que trae la app) y lo conecta como un segundo CD. Dentro de Windows, abre esa unidad y ejecuta virtio-win-guest-tools: después ya puedes cambiar la resolución.
- **La ventana de Windows tiene nombre e ícono propios** en el Dock («Windows», con su propio parche). Por eso esta versión descarga un QEMU nuevo la próxima vez que lances Windows (unos 12 MB); el anterior se borra.
- **F1–F12 en la Touch Bar mientras usas Windows:** un interruptor en Integración. Es el mismo ajuste que «Teclas de función» en Ajustes del Sistema → Teclado.
- **Duplicar una cápsula** desde el hangar: otra cápsula igual, junto a la original y con su propia dirección de red. En APFS es al instante y no ocupa espacio extra hasta que algo cambia.
- **Elegir el motor de cada cápsula** (Mac con Apple Silicon): en Editar ajustes → Motor, «GPU» hace que **Lanzar** (y ⌘↩) usen el motor GPU. Junto a él aparece **Motor normal**, para lanzarla esa vez con el de Apple.

## Novedades de la 1.6.1

- Las cápsulas de Windows 11 piden macOS 15 Sequoia o más nuevo (QEMU y algunas de sus bibliotecas se compilan para esa versión). En una Mac con Intel y macOS 14, la app ya no ofrece Windows en vez de fallar al lanzarlo.

## Novedades de la 1.6

- **Windows 11 en Mac con Intel.** Al crear una cápsula, elige **Windows 11** en «Sistema». Corre con QEMU (sobre el hipervisor de Apple), en su propia ventana, con firmware UEFI compatible con Arranque seguro y un TPM 2.0 virtual: lo que pide Windows 11 para instalarse sin trucos.
- **QEMU se descarga al usarlo.** La app no crece: la primera vez que lanzas una cápsula de Windows, la lista de prevuelo ofrece **Descargar QEMU**. Se baja una sola vez desde esta misma versión en GitHub, se revisa contra la huella que trae la app y queda en tu Mac.
- **Para instalar:** descarga de Microsoft la ISO de Windows 11 para dispositivos x64 (hay un botón en la lista de prevuelo), conéctala y pulsa **Lanzar**. La app aprieta por ti la tecla de «Press any key to boot from CD or DVD».
- Windows trae red, sonido, USB y la pantalla con la resolución que elijas. Para cambiar la resolución desde Windows, instala dentro los controladores virtio (virtio-win). Todavía no hay carpeta compartida, esclusa ni portapapeles con Windows.
- **Apagar** le pide a Windows que se apague, como el botón de una PC. ABORTAR corta la corriente. Lo que dice QEMU queda en **Registro**.
- Las instantáneas de una cápsula de Windows también guardan su firmware y su TPM.

## Novedades de la 1.5

- **Motor GPU (experimental).** En Mac con Apple Silicon y macOS 15 o más nuevo, **Lanzar con GPU** arranca la cápsula con libkrun en vez del hipervisor de Apple, en su propia ventana. Linux recibe una tarjeta de video que puede llevar sus gráficos 3D (Vulkan, con Venus) a la GPU de la Mac.
- **Antes de la primera vez:** con Linux instalado, lánzalo con el motor normal y pega en su Terminal el comando de **Preparar Linux** (en la barra de mandos). Después apágalo y pulsa **Lanzar con GPU**.
- Esta primera etapa prueba lo básico: que Linux arranque, se vea y responda al teclado (todo, también ⌘) y al puntero. Todavía no tiene red, carpeta compartida, esclusa, sonido ni portapapeles, y la aceleración 3D dentro de Linux llega en la siguiente.
- Las dos formas de lanzar no pueden usar el mismo disco a la vez: mientras una cápsula corre con un motor, el otro espera.
- La app pesa más: el motor trae libkrun, virglrenderer, MoltenVK y un firmware EFI. En Mac con Intel todo sigue igual.

## Novedades de la 1.4.3

- **F1–F12 en la Touch Bar.** En una MacBook con Touch Bar, al hacer clic dentro de Linux la Touch Bar muestra las teclas de función y cada una llega a Linux. Las teclas que tengas apretadas en el teclado se suman: ⌥ + F4 llega como Alt + F4.
- Si prefieres las teclas del propio macOS: Ajustes del Sistema → Teclado → Funciones rápidas de teclado → Teclas de función → + → Andromeda Capsule.

## Novedades de la 1.4.2

- **Sin mascota.** Bip ya no aparece. Su lugar lo toma el parche de la misión: en la plataforma vacía, en el manual de vuelo y, apagado, cuando el disco de una cápsula no está conectado.

## Novedades de la 1.4.1

- **Se actualiza sin llave.** El repositorio ya es público: la app recibe las versiones nuevas sola, sin pedir una llave de GitHub. Si guardaste una antes, se borra de tu Mac porque ya no hace falta.
- El tiempo de misión (T+) se lee bien en los temas claros, como Sakura: ahora va sobre vidrio oscuro.

## Novedades de la 1.4

- **Pantalla completa.** Con la cápsula en órbita, pulsa **Pantalla completa** (o el botón verde de la ventana): Linux ocupa toda la pantalla, sin la consola alrededor. Para salir, lleva el cursor al borde de arriba y pulsa **Salir de pantalla completa**.
- **Disco con el tamaño exacto.** Al crear una cápsula escribes los GB que quieras (de 8 a 4096), en vez de elegir de una lista.
- **Núcleos de verdad.** En un Mac Intel, el formulario dice cuántos hilos y cuántos núcleos tiene tu Mac (por ejemplo, 12 hilos y 6 núcleos) y avisa cuando le das a la cápsula más procesadores que núcleos.
- **Resolución fija o adaptable.** En **Editar ajustes → Pantalla** puedes apagar «Ajustar la resolución al tamaño de la ventana»: Linux se queda con la resolución elegida y la app la amplía. Sirve si a pantalla completa Linux se ve diminuto o va lento.
- **Aviso al compartir todo el disco.** Si la carpeta compartida es todo el disco de la Mac o toda tu carpeta personal, la app avisa que Linux podría cambiar o borrar tus archivos.
- El formulario de la cápsula ya no se sale de la pantalla en una Mac con pantalla chica: si no cabe, se puede recorrer.

## Novedades de la 1.3.1

- La bandeja de la esclusa ordena los archivos por cuándo llegaron, lo más nuevo arriba.
- El selector de tema ya se lee bien al pasar de un tema oscuro a Sakura y de regreso.
- Arranque seguro más rápido: un tema recién elegido queda a prueba unos segundos, así que si llegara a cerrar la app, la siguiente vez abre de inmediato con el tema Sala de control.

## Novedades de la 1.3

- **Esclusa de carga: arrastra archivos entre la Mac y Linux.** Suelta archivos o carpetas del Finder sobre la pantalla de la cápsula y aparecen en Linux, en la carpeta Esclusa. Lo que Linux guarde en esa carpeta llega a la bandeja **Esclusa de carga** de la app, y de ahí lo arrastras al Finder, al escritorio o a otra app.
- **Una sola vez por cápsula**, pega dentro de Linux el comando que muestra la bandeja en «Conectarla en Linux». Desde entonces la esclusa queda conectada en cada arranque.
- Se puede apagar por cápsula en **Lista de prevuelo → Integración**.
- El nombre de la cápsula ya no se corta en la cabecera cuando la ventana es angosta.

Lo que no se puede: sacar un archivo arrastrándolo directo desde la ventana de Linux hasta el escritorio de la Mac. Para eso se usa la carpeta Esclusa.

## Novedades de la 1.2.1

- **Corregido: la app se cerraba con el tema Lluvia de código** y ya no volvía a abrir. El fondo de ese tema se dibujaba de una forma que macOS rechaza; ahora se dibuja de otra.
- **Arranque seguro.** Si alguna vez la app se cierra sola al abrir, la siguiente vez arranca con el tema Sala de control y sin dibujo de fondo, y te lo avisa, para que nunca te quedes sin poder entrar.
- Antes de publicar cada versión, GitHub abre la app y la hace recorrer todos los temas; si se cierra sola, la versión no se publica.

## Novedades de la 1.2

- **Se actualiza sola.** Busca versiones nuevas en GitHub al abrirla y cada seis horas, las descarga, comprueba que lleguen completas y con su firma intacta, y se instala cuando cierras la app. **Reiniciar y actualizar** la instala al momento. Se controla en **Cabina → Actualizar sola** y en **Andromeda Capsule → Buscar actualizaciones…**.
- Si el repositorio es privado, pega en **Cabina** una llave de GitHub de solo lectura para recibir las versiones nuevas.

## Novedades de la 1.1

- **Cápsulas en discos externos.** Al crear una cápsula, en «Dónde se guarda» eliges un disco externo (o cualquier carpeta) y corre desde ahí sin ocupar espacio en tu Mac. La app revisa el disco antes de crearla: avisa si no es APFS y no deja usar discos de solo lectura ni FAT32.
- **Disco desconectado.** Si el disco no está conectado, la cápsula sigue en la lista con «Pérdida de señal» y vuelve sola al conectarlo, aunque el disco haya cambiado de nombre.
- **Importar cápsula…** ahora pregunta si quieres usarla desde donde está o copiarla a tu Mac.

La 1.0 trajo las cápsulas Linux con el hipervisor de Apple, el medidor de oxígeno (RAM) con válvula automática, suspender y continuar (Apple Silicon), instantáneas, exportar e importar, siete temas y español e inglés. Los detalles están en el README.
