/* Preloaded (LD_PRELOAD) in the runs with AddressSanitizer: Agentica ends with _exit, which skips the leak check that
   the sanitizer makes at exit, so it is made here, in a process that loaded db_postgres. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <link.h>
#include <string.h>
#include <sys/syscall.h>
#include <unistd.h>

static int is_module(struct dl_phdr_info *info, size_t size, void *data) {
  (void)size;
  (void)data;
  return info->dlpi_name && strstr(info->dlpi_name, "libdb_postgres.so") != NULL;
}

void _exit(int status) {
  void *check = dlsym(RTLD_DEFAULT, "__lsan_do_recoverable_leak_check");
  if (check && dl_iterate_phdr(is_module, NULL)) {
    int (*run)(void);
    memcpy(&run, &check, sizeof run);
    (void)run();
  }
  syscall(SYS_exit_group, status);
  __builtin_unreachable();
}
