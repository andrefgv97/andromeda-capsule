// Un sistema mínimo que solo escucha teclas y el botón de encendido, y los anuncia por el puerto 0x402 (sin interrupciones).
#define _GNU_SOURCE
#include <dirent.h>
#include <fcntl.h>
#include <linux/input.h>
#include <poll.h>
#include <pthread.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/io.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
static pthread_mutex_t llave = PTHREAD_MUTEX_INITIALIZER;
static void di(const char *f, ...) { char b[600]; va_list a; va_start(a, f); int n = vsnprintf(b, sizeof b, f, a); va_end(a); pthread_mutex_lock(&llave); for (int i = 0; i < n && i < (int)sizeof b; i++) outb(b[i], 0x402); pthread_mutex_unlock(&llave); }
static void *carga(void *p) { unsigned s = (unsigned)(long)p; volatile double x = 1; for (;;) { long v = rand_r(&s) % 3000000; for (long i = 0; i < v; i++) x = x * 1.0000001 + 1e-9; struct timespec d = { 0, rand_r(&s) % 4000000 }; nanosleep(&d, 0); } return 0; }
static void escribe(const char *r, int c) { char b[12]; int h = open(r, O_WRONLY); if (h >= 0) { int n = snprintf(b, sizeof b, "%d\n", c); if (write(h, b, n) < 0) {} close(h); } }
static void *mudanza(void *p) { unsigned s = 9; int cpus = (int)(long)p; for (;;) { escribe("/proc/irq/1/smp_affinity_list", rand_r(&s) % cpus); escribe("/proc/irq/9/smp_affinity_list", rand_r(&s) % cpus); struct timespec d = { 0, 20000000 + rand_r(&s) % 200000000 }; nanosleep(&d, 0); } return 0; }
static void interrupciones(void) { char l[1000]; FILE *f = fopen("/proc/interrupts", "r"); while (f && fgets(l, sizeof l, f)) if (strstr(l, "i8042") || strstr(l, "acpi") || strstr(l, "timer") || strstr(l, "virtio")) di("I %s", l); if (f) fclose(f); }
int main(void) {
  mkdir("/proc", 0755); mkdir("/sys", 0755); mkdir("/dev", 0755); mount("proc", "/proc", "proc", 0, 0); mount("sys", "/sys", "sysfs", 0, 0); mount("dev", "/dev", "devtmpfs", 0, 0);
  if (iopl(3)) { printf("sin permiso de puertos\n"); for (;;) pause(); }
  char linea[2000] = ""; FILE *f = fopen("/proc/cmdline", "r"); if (f) { if (!fgets(linea, sizeof linea, f)) linea[0] = 0; fclose(f); }
  sleep(2);
  struct pollfd p[32]; int n = 0; char nombre[32][100];
  for (int i = 0; i < 32; i++) { char r[40]; snprintf(r, sizeof r, "/dev/input/event%d", i); int h = open(r, O_RDONLY | O_NONBLOCK); if (h < 0) continue; nombre[n][0] = 0; ioctl(h, EVIOCGNAME(sizeof nombre[n]), nombre[n]); p[n] = (struct pollfd){ h, POLLIN, 0 }; di("D %d %s\n", n, nombre[n]); n++; }
  int cpus = sysconf(_SC_NPROCESSORS_ONLN); pthread_t t; if (strstr(linea, "carga")) for (long i = 0; i < cpus; i++) pthread_create(&t, 0, carga, (void *)(i + 3)); if (strstr(linea, "muda")) pthread_create(&t, 0, mudanza, (void *)(long)cpus);
  di("LISTO %d procesadores, %d aparatos\n", cpus, n); interrupciones();
  long cuenta = 0;
  for (;;) {
    int r = poll(p, n, 5000);
    if (r == 0) { interrupciones(); continue; }
    for (int i = 0; i < n; i++) if (p[i].revents & POLLIN) { struct input_event e; while (read(p[i].fd, &e, sizeof e) == sizeof e) if (e.type == EV_KEY && e.value != 2) di("E %ld %d %d %d\n", ++cuenta, i, e.code, e.value); else if (e.type == EV_SYN && e.code == SYN_DROPPED) di("X %d\n", i); }
  }
}
