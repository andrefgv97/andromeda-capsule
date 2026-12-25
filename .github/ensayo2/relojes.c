// Un sistema mínimo que solo duerme ratos cortos en cada procesador y avisa si alguno no despierta a tiempo.
#define _GNU_SOURCE
#include <pthread.h>
#include <sched.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
static _Atomic long long ultimo[64]; static _Atomic long vueltas[64], tardes[64]; static int n;
static long long ahora(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1000000000LL + t.tv_nsec; }
static void fijar(int c) { cpu_set_t s; CPU_ZERO(&s); CPU_SET(c, &s); sched_setaffinity(0, sizeof s, &s); }
static void leer(const char *r) { char b[200] = ""; FILE *f = fopen(r, "r"); if (f) { if (!fgets(b, sizeof b, f)) b[0] = 0; fclose(f); } printf("%s: %s", strrchr(r, '/') + 1, b[0] ? b : "?\n"); }
static void *hilo(void *p) {
  int c = (int)(long)p; unsigned s = 7 * c + 1; fijar(c);
  for (;;) {
    long us = 200 + rand_r(&s) % (rand_r(&s) % 8 ? 20000 : 400000); struct timespec d = { us / 1000000, us % 1000000 * 1000 };
    long long a = ahora(); clock_nanosleep(CLOCK_MONOTONIC, 0, &d, 0); long long r = ahora() - a - us * 1000;
    if (r > 500000000) { tardes[c]++; printf("TARDE procesador %d: pidió %ld ms y despertó %lld ms después de eso (vuelta %ld)\n", c, us / 1000, r / 1000000, (long)vueltas[c]); }
    ultimo[c] = ahora(); vueltas[c]++;
  }
}
static void *guardia(void *p) {
  int c = (int)(long)p; long long dicho[64] = {0}; fijar(c);
  for (int i = 0;; i++) {
    struct timespec d = { 1, 0 }; clock_nanosleep(CLOCK_MONOTONIC, 0, &d, 0);
    for (int k = 0; k < n; k++) { long long t = ahora() - ultimo[k]; if (t > 4000000000LL && ahora() - dicho[k] > 10000000000LL) { dicho[k] = ahora(); printf("PARADO procesador %d desde hace %lld s (lo ve el %d)\n", k, t / 1000000000, c); } }
    if (c == 0 && i % 60 == 59) { printf("minuto %d:", i / 60 + 1); for (int k = 0; k < n; k++) printf(" %ld/%ld", (long)vueltas[k], (long)tardes[k]); printf("\n"); }
  }
}
int main(void) {
  mkdir("/proc", 0755); mkdir("/sys", 0755); mount("proc", "/proc", "proc", 0, 0); mount("sys", "/sys", "sysfs", 0, 0); setvbuf(stdout, 0, _IOLBF, 0);
  n = sysconf(_SC_NPROCESSORS_ONLN); printf("LISTO %d procesadores\n", n);
  leer("/sys/devices/system/clocksource/clocksource0/current_clocksource"); leer("/sys/devices/system/clockevents/clockevent0/current_device"); leer("/sys/devices/system/clockevents/broadcast/current_device");
  for (int k = 0; k < n; k++) ultimo[k] = ahora();
  pthread_t t; for (long k = 0; k < n; k++) { pthread_create(&t, 0, hilo, (void *)k); pthread_create(&t, 0, guardia, (void *)k); }
  for (;;) pause();
}
