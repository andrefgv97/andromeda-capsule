// La interfaz de C de libkrun v1.19.8 (máquina, pantalla, dispositivos de entrada, red y carpetas).
#ifndef ANDROMEDA_CKRUN_PUENTE_H
#define ANDROMEDA_CKRUN_PUENTE_H

#include <libkrun.h>
#include <libkrun_display.h>
#include <libkrun_input.h>

// Swift no importa las macros con operaciones; aquí quedan como constantes.
static const uint32_t ANDROMEDA_VIRGL_VENUS = VIRGLRENDERER_VENUS;
static const uint32_t ANDROMEDA_VIRGL_NO_VIRGL = VIRGLRENDERER_NO_VIRGL;
static const uint32_t ANDROMEDA_DISCO_RAW = KRUN_DISK_FORMAT_RAW;
// La tarjeta de red con gvproxy en modo vfkit: los mismos rasgos que krunkit y el saludo de vfkit.
static const uint32_t ANDROMEDA_RED_RASGOS = COMPAT_NET_FEATURES;
static const uint32_t ANDROMEDA_RED_VFKIT = NET_FLAG_VFKIT;

#endif
