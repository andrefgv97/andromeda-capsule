#!/usr/bin/env python3
"""Resume un informe de fallos de macOS (.ips): por qué se cerró la app y en qué función estaba.

Uso:  python3 herramientas/resumir_fallo.py <informe.ips> | xcrun swift-demangle
"""
import json
import pathlib
import sys


def main() -> None:
    texto = pathlib.Path(sys.argv[1]).read_text(errors="replace")
    _, _, cuerpo = texto.partition("\n")
    try:
        datos = json.loads(cuerpo)
    except ValueError:
        # Formato antiguo o desconocido: se muestra el principio tal cual.
        print(texto[:8000])
        return

    excepcion = datos.get("exception", {})
    print("Excepción:", excepcion.get("type"), excepcion.get("signal"), excepcion.get("codes"), excepcion.get("subtype", ""))
    terminacion = datos.get("termination", {})
    if terminacion:
        print("Terminación:", terminacion.get("indicator"), terminacion.get("namespace"), terminacion.get("code"))
    for origen, mensajes in (datos.get("asi") or {}).items():
        print(f"Mensaje de {origen}:", " | ".join(str(m) for m in mensajes))

    imagenes = datos.get("usedImages", [])

    def nombre(indice: int) -> str:
        if 0 <= indice < len(imagenes):
            return imagenes[indice].get("name", "?")
        return "?"

    def mostrar(marcos: list, limite: int) -> None:
        for marco in marcos[:limite]:
            simbolo = marco.get("symbol") or hex(marco.get("imageOffset", 0))
            print(f"    {nombre(marco.get('imageIndex', -1))}  {simbolo} + {marco.get('symbolLocation', 0)}")

    if datos.get("lastExceptionBacktrace"):
        print("Última excepción lanzada:")
        mostrar(datos["lastExceptionBacktrace"], 40)

    hilos = datos.get("threads", [])
    if hilos:
        indice = datos.get("faultingThread", 0)
        hilo = hilos[indice] if indice < len(hilos) else hilos[0]
        print(f"Hilo que falló: {hilo.get('name', indice)} (cola: {hilo.get('queue', '?')})")
        mostrar(hilo.get("frames", []), 60)


if __name__ == "__main__":
    main()
