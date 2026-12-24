"""Escribe en su salida lo que suena en las bocinas de Windows (s16le), hasta que lo cierren. Necesita PyAudioWPatch."""
import sys

import pyaudiowpatch as pyaudio

audio = pyaudio.PyAudio()
bocinas = audio.get_default_wasapi_loopback()
canales, ritmo = int(bocinas["maxInputChannels"]), int(bocinas["defaultSampleRate"])
print(f"Escuchando {bocinas['name']}: {canales} canales a {ritmo} Hz", file=sys.stderr, flush=True)
flujo = audio.open(format=pyaudio.paInt16, channels=canales, rate=ritmo, input=True, input_device_index=bocinas["index"], frames_per_buffer=1024)
while True:
    sys.stdout.buffer.write(flujo.read(1024, exception_on_overflow=False))
    sys.stdout.buffer.flush()
