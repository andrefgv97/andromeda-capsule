## Instalar

1. Descarga **Andromeda-Capsule-mac.zip** (abajo, en Assets) y ábrelo.
2. Arrastra **Andromeda Capsule** a tu carpeta Aplicaciones.
3. La primera vez, macOS avisa que no puede comprobar la app porque no está notarizada por Apple. Ciérralo y ve a **Ajustes del Sistema → Privacidad y seguridad**; abajo aparece Andromeda Capsule con el botón **Abrir de todos modos**.

También puedes quitar el aviso desde la Terminal:

```bash
xattr -dr com.apple.quarantine "/Applications/Andromeda Capsule.app"
```

Funciona en Mac con Apple Silicon y con Intel, con macOS 14 Sonoma o más nuevo. En Mac con Intel está todo menos Suspender, porque macOS solo permite guardar el estado de una máquina virtual en Apple Silicon.

## Novedades

Primera versión: cápsulas Linux con el hipervisor de Apple, medidor de oxígeno (RAM) con válvula automática, suspender y continuar (Apple Silicon), instantáneas, exportar e importar, siete temas y español e inglés. Los detalles están en el README.
