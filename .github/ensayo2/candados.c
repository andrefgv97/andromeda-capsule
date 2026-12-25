// Un sistema mínimo que pelea sin parar por un candado del núcleo (el de la memoria libre) y avisa por 0x402 si alguien se queda quieto.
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
#include <sys/mman.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/sysinfo.h>
#include <time.h>
#include <unistd.h>
static _Atomic long cuenta[64]; static int cpus, hilos;
static void di(const char *f, ...) { char b[900]; va_list a; va_start(a, f); int n = vsnprintf(b, sizeof b, f, a); va_end(a); if (n > (int)sizeof b) n = sizeof b; for (int i = 0; i < n; i++) outb(b[i], 0x402); }
static void fijar(int c) { cpu_set_t s; CPU_ZERO(&s); CPU_SET(c, &s); sched_setaffinity(0, sizeof s, &s); }
static void *contar(void *p) { int i = (int)(long)p; fijar(i % cpus); static __thread char b[65536]; for (;; cuenta[i]++) { int h = open("/proc/pagetypeinfo", O_RDONLY); while (read(h, b, sizeof b) > 0); close(h); } return 0; }
static void *pedir(void *p) { int i = (int)(long)p; unsigned s = i; fijar(i % cpus); for (;; cuenta[i]++) { size_t n = (size_t)(256 + rand_r(&s) % 2048) * 4096; char *m = mmap(0, n, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); if (m == MAP_FAILED) continue; madvise(m, n, MADV_NOHUGEPAGE); for (size_t k = 0; k < n; k += 4096) m[k] = 1; munmap(m, n); } return 0; }
static void linea_de(const char *que) { char l[1000]; FILE *f = fopen("/proc/interrupts", "r"); while (f && fgets(l, sizeof l, f)) if (strstr(l, que)) di("I %s", l); if (f) fclose(f); }
int main(void) {
  mkdir("/proc", 0755); mkdir("/sys", 0755); mount("proc", "/proc", "proc", 0, 0); mount("sys", "/sys", "sysfs", 0, 0);
  if (iopl(3)) for (;;) pause();
  sleep(1); cpus = sysconf(_SC_NPROCESSORS_ONLN); struct sysinfo si; sysinfo(&si); size_t total = si.freeram / 2 / 8192 * 8192;
  // Muchas páginas libres sueltas: contarlas tarda, y mientras tanto el candado está tomado.
  char *m = mmap(0, total, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0); madvise(m, total, MADV_NOHUGEPAGE); for (size_t k = 0; k < total; k += 4096) m[k] = 1; for (size_t k = 0; k < total; k += 8192) madvise(m + k, 4096, MADV_DONTNEED);
  hilos = cpus * 2; pthread_t t; for (long i = 0; i < hilos; i++) pthread_create(&t, 0, i % 4 == 0 ? contar : pedir, (void *)i);
  di("LISTO %d procesadores\n", cpus); linea_de("latform"); linea_de("escheduling"); linea_de("unction call");
  long antes[64] = {0}; int quieto[64] = {0};
  for (int s = 1;; s++) {
    sleep(1); long suma = 0; for (int i = 0; i < hilos; i++) { long v = cuenta[i]; suma += v; quieto[i] = v == antes[i] ? quieto[i] + 1 : 0; antes[i] = v; if (quieto[i] == 5) di("QUIETO el hilo %d (procesador %d)\n", i, i % cpus); }
    di("S %d %ld\n", s, suma); if (s % 30 == 0) linea_de("latform");
  }
}
