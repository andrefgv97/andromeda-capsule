// Un sistema mínimo con un solo proceso que duerme ratos cortos mientras todo lo demás está quieto. Cada despertar lo anuncia por 0x402.
#define _GNU_SOURCE
#include <poll.h>
#include <pthread.h>
#include <sched.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/io.h>
#include <sys/mount.h>
#include <sys/stat.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>
static _Atomic int trabajar; static int cpus;
static void di(const char *b) { while (*b) outb(*b++, 0x402); }
static long long ahora(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1000000000LL + t.tv_nsec; }
static void fijar(int c) { cpu_set_t s; CPU_ZERO(&s); CPU_SET(c, &s); sched_setaffinity(0, sizeof s, &s); }
// Los demás procesadores trabajan un rato entre una siesta y otra, como en un arranque.
static void *otro(void *p) { fijar((int)(long)p); volatile double x = 1; int visto = 0; for (;;) { while (trabajar == visto) syscall(202, &trabajar, 0, visto, 0, 0, 0); visto = trabajar; long long fin = ahora() + (visto % 7) * 20000000LL; while (ahora() < fin) for (int i = 0; i < 20000; i++) x = x * 1.0000001 + 1e-9; } return 0; }
int main(void) {
  mkdir("/proc", 0755); mkdir("/sys", 0755); mount("proc", "/proc", "proc", 0, 0); mount("sys", "/sys", "sysfs", 0, 0);
  if (iopl(3)) for (;;) pause();
  char linea[2000] = "", b[200]; FILE *f = fopen("/proc/cmdline", "r"); if (f) { if (!fgets(linea, sizeof linea, f)) linea[0] = 0; fclose(f); }
  sleep(1); cpus = sysconf(_SC_NPROCESSORS_ONLN); int acompanado = strstr(linea, "trabajo") != 0; pthread_t t; if (acompanado) for (long i = 0; i < cpus; i++) pthread_create(&t, 0, otro, (void *)i);
  di("LISTO\n"); unsigned s = 11; long n = 0; long long peor = 0;
  for (;; n++) {
    int c = rand_r(&s) % cpus, ms = rand_r(&s) % 3 ? 333 : 1 + rand_r(&s) % 900; if (rand_r(&s) % 3 == 0) fijar(c);
    if (acompanado) { trabajar++; syscall(202, &trabajar, 1, 64, 0, 0, 0); }
    snprintf(b, sizeof b, "D %ld %d %d\n", n, c, ms); di(b); long long a = ahora(); struct pollfd p = { -1, 0, 0 }; poll(&p, 1, ms); long long r = (ahora() - a) / 1000000 - ms; if (r > peor) peor = r;
    snprintf(b, sizeof b, "S %ld %lld %lld\n", n, r, peor); di(b);
  }
}
