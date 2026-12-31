// SPDX-License-Identifier: Apache-2.0
// Temporary browser crash diagnostics: preloadable SIGSEGV reporter for musl.
#define _GNU_SOURCE
#include <signal.h>
#include <stdint.h>
#include <stddef.h>
#include <ucontext.h>

extern long write(int, const void *, unsigned long);
extern long read(int, void *, unsigned long);
extern int open(const char *, int, ...);
extern int close(int);
extern int sigaction(int, const struct sigaction *, struct sigaction *);
extern int sigaltstack(const stack_t *, stack_t *);
extern void _exit(int);

static unsigned char altstack[65536] __attribute__((aligned(16)));

static void out(const char *s) {
  unsigned long n = 0;
  while (s[n]) ++n;
  long off = 0;
  while (off < (long)n) {
    long w = write(2, s + off, (unsigned long)((long)n - off));
    if (w <= 0) break;
    off += w;
  }
}

static void hex(uint64_t v) {
  char buf[19];
  static const char digits[] = "0123456789abcdef";
  buf[0] = '0';
  buf[1] = 'x';
  for (int i = 0; i < 16; ++i) buf[2 + i] = digits[(v >> (60 - i * 4)) & 15];
  buf[18] = 0;
  out(buf);
}

static void label_hex(const char *label, uint64_t v) {
  out(label);
  hex(v);
  out("\n");
}

static void dump_file(const char *path) {
  int fd = open(path, 0);
  if (fd < 0) {
    out("(open failed) ");
    out(path);
    out("\n");
    return;
  }
  char buf[2048];
  long n;
  while ((n = read(fd, buf, sizeof(buf))) > 0) {
    long off = 0;
    while (off < n) {
      long w = write(2, buf + off, (unsigned long)(n - off));
      if (w <= 0) break;
      off += w;
    }
  }
  close(fd);
}

static void crash_handler(int sig, siginfo_t *info, void *context) {
  ucontext_t *uc = (ucontext_t *)context;
  out("\n=== CRASH sig=");
  hex((uint64_t)sig);
  out(" ===\n");
  if (info) {
    label_hex("si_code=", (uint64_t)(unsigned)info->si_code);
    label_hex("si_addr=", (uint64_t)(uintptr_t)info->si_addr);
  }
  if (uc) {
    for (int i = 0; i <= 30; ++i) {
      out(i < 10 ? "x0" : "x");
      char d[4];
      int k = 0;
      if (i >= 10) d[k++] = (char)('0' + (i / 10));
      d[k++] = (char)('0' + (i % 10));
      d[k++] = '=';
      d[k] = 0;
      out(d);
      hex((uint64_t)uc->uc_mcontext.regs[i]);
      out(i % 4 == 3 ? "\n" : " ");
    }
    out("\n");
    label_hex("sp=", (uint64_t)uc->uc_mcontext.sp);
    label_hex("pc=", (uint64_t)uc->uc_mcontext.pc);
    label_hex("pstate=", (uint64_t)uc->uc_mcontext.pstate);
    label_hex("fault_address=", (uint64_t)uc->uc_mcontext.fault_address);
  }
  out("=== MAPS ===\n");
  dump_file("/proc/self/maps");
  out("=== STATUS ===\n");
  dump_file("/proc/self/status");
  out("=== END CRASH ===\n");
  _exit(128 + sig);
}

static void arm(void) {
  stack_t ss;
  ss.ss_sp = altstack;
  ss.ss_flags = 0;
  ss.ss_size = sizeof(altstack);
  sigaltstack(&ss, 0);
  struct sigaction action;
  for (int i = 0; i < (int)sizeof(action); ++i) ((char *)&action)[i] = 0;
  action.sa_sigaction = crash_handler;
  action.sa_flags = SA_SIGINFO | SA_ONSTACK | SA_RESETHAND;
  sigemptyset(&action.sa_mask);
  const int signals[] = {SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGABRT, SIGSYS, SIGTRAP};
  for (unsigned i = 0; i < sizeof(signals) / sizeof(signals[0]); ++i)
    sigaction(signals[i], &action, 0);
  out("[crashdump] armed\n");
}

__attribute__((used, section(".init_array")))
static void (*const crashdump_init)(void) = arm;
