## Instalar

1. Descarga **Andromeda-Capsule-mac.zip** (abajo, en Assets) y ábrelo.
2. Arrastra **Andromeda Capsule** a tu carpeta Aplicaciones.
3. La primera vez, macOS avisa que no puede comprobar la app porque no está notarizada por Apple. Ciérralo y ve a **Ajustes del Sistema → Privacidad y seguridad**; abajo aparece Andromeda Capsule con el botón **Abrir de todos modos**.

También puedes quitar el aviso desde la Terminal:

```bash
xattr -dr com.apple.quarantine "/Applications/Andromeda Capsule.app"
```

Funciona en Mac con Apple Silicon y con Intel, con macOS 14 Sonoma o más nuevo. En Mac con Intel está todo menos Suspender, porque macOS solo permite guardar el estado de una máquina virtual en Apple Silicon, y el motor GPU, que solo existe para Apple Silicon (con macOS 15 o más nuevo).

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
