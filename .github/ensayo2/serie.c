// Un sistema mínimo que escribe sin parar por el puerto serie (interrupción 4, por flanco) y avisa por 0x402 si se traba.
#define _GNU_SOURCE
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <stdarg.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/io.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>
static pthread_mutex_t llave = PTHREAD_MUTEX_INITIALIZER; static _Atomic long vueltas, letras; static _Atomic int paso; static int cpus;
static void di(const char *f, ...) { char b[900]; va_list a; va_start(a, f); int n = vsnprintf(b, sizeof b, f, a); va_end(a); if (n > (int)sizeof b) n = sizeof b; pthread_mutex_lock(&llave); for (int i = 0; i < n; i++) outb(b[i], 0x402); pthread_mutex_unlock(&llave); }
static void mostrar(const char *r, const char *busca) { char l[1000]; FILE *f = fopen(r, "r"); while (f && fgets(l, sizeof l, f)) if (!busca || strstr(l, busca)) di("  %s", l); if (f) fclose(f); }
static void *carga(void *p) { unsigned s = (unsigned)(long)p; volatile double x = 1; for (;;) { long v = rand_r(&s) % 3000000; for (long i = 0; i < v; i++) x = x * 1.0000001 + 1e-9; struct timespec d = { 0, rand_r(&s) % 4000000 }; nanosleep(&d, 0); } return 0; }
static void *guardia(void *p) {
  long antes = -1; int quieto = 0; (void)p;
  for (int i = 1;; i++) {
    sleep(1); long v = vueltas * 1000003 + letras + paso;
    if (v == antes) quieto++; else { if (quieto >= 4) di("SIGUE tras %d s quieto\n", quieto); quieto = 0; }
    antes = v;
    if (quieto == 4) { di("ATORADO en la vuelta %ld, paso %d, letras %ld (0 abrir, 1 ajustar, 2 escribir, 3 vaciar, 4 cerrar)\n", (long)vueltas, (int)paso, (long)letras); mostrar("/proc/interrupts", "ttyS0"); mostrar("/proc/tty/driver/serial", "0:"); di("  IER %02x LSR %02x MCR %02x\n", inb(0x3f9), inb(0x3fd), inb(0x3fc)); }
    if (quieto == 14) { di("MUERTO\n"); mostrar("/proc/interrupts", "ttyS0"); }
    if (i % 20 == 0) di("minuto %d.%d: %ld vueltas, %ld letras\n", i / 60, i % 60 / 6, (long)vueltas, (long)letras);
  }
  return 0;
}
int main(void) {
  mkdir("/proc", 0755); mkdir("/sys", 0755); mkdir("/dev", 0755); mount("proc", "/proc", "proc", 0, 0); mount("sys", "/sys", "sysfs", 0, 0); mount("dev", "/dev", "devtmpfs", 0, 0);
  if (iopl(3)) { printf("sin permiso de puertos\n"); for (;;) pause(); }
  char linea[2000] = ""; FILE *f = fopen("/proc/cmdline", "r"); if (f) { if (!fgets(linea, sizeof linea, f)) linea[0] = 0; fclose(f); }
  sleep(1); cpus = sysconf(_SC_NPROCESSORS_ONLN); pthread_t t; if (strstr(linea, "carga")) for (long i = 0; i < cpus; i++) pthread_create(&t, 0, carga, (void *)(i + 3));
  di("LISTO %d procesadores\n", cpus); pthread_create(&t, 0, guardia, 0);
  unsigned s = 5; char b[4000]; for (unsigned i = 0; i < sizeof b; i++) b[i] = i % 80 == 79 ? '\n' : 'a' + i % 26;
  for (;; vueltas++) {
    cpu_set_t c; CPU_ZERO(&c); CPU_SET(rand_r(&s) % cpus, &c); sched_setaffinity(0, sizeof c, &c);
    paso = 0; int h = open("/dev/ttyS0", O_RDWR | O_NOCTTY); if (h < 0) { di("no abre\n"); sleep(1); continue; }
    paso = 1; struct termios a; tcgetattr(h, &a); cfmakeraw(&a); cfsetspeed(&a, B115200); tcsetattr(h, TCSAFLUSH, &a);
    for (int k = rand_r(&s) % 12; k >= 0; k--) { paso = 2; int n = 1 + rand_r(&s) % (rand_r(&s) % 3 ? 60 : 3000), r = write(h, b, n); if (r > 0) letras += r; if (rand_r(&s) % 2) { paso = 3; tcsetattr(h, TCSAFLUSH, &a); } if (rand_r(&s) % 4 == 0) usleep(rand_r(&s) % 3000); }
    paso = 4; close(h);
  }
}
