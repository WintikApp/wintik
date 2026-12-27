// Speeds up old 32-bit games the person has chosen. Their arithmetic (x87) is very slow in
// Rosetta; x87sidecar (Vendor/x87sidecar) replaces that part of it in the game's own memory.
// Wine starts each Windows program as a new process, so this library, loaded into all of them,
// starts the chosen ones a second time under the sidecar. x87sidecar and the list of folders,
// x87.txt, lie next to this library. Whatever goes wrong, the game starts the usual way.
//
// Age of Empires II: Definitive Edition gets help of another kind, if its folder is in aoe2.txt.
// Its protection raises thousands of illegal-instruction exceptions a second, each of them slow
// in Rosetta. It moves over to a copy of the engine whose ntdll delivers the very same exceptions
// without that detour (Vendor/engine-fixes), together with a sidecar of its own.
//
// The 64-bit programs of the games in d3dmetal.txt move over to the copy of the engine that holds
// Apple's DirectX 12 (see D3DMetal.swift). Steam itself, which starts them, stays where it is.
#include <ctype.h>
#include <dlfcn.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/param.h>
#include <unistd.h>

#define MARK "WINTIK_X87_PID"
#define METAL "WINTIK_D3DMETAL"
// Where GStreamer keeps its list of plugins; every engine has its own, see Engine.swift.
#define PLUGINS "GST_REGISTRY"

// The program's half of the meeting with the sidecar, see scripts/x87.sh.
void x87_coop_handshake(void);
void list_plugins(void);   // Shim/plugins.c

// The processor a Windows program is for (0x14c is 32-bit Intel, 0x8664 is 64-bit), or 0.
// For the latter also where its code will lie in memory.
static int machine(int fd, uint64_t *code, uint64_t *end) {
    unsigned char dos[64], pe[24 + 32], section[40];
    uint32_t at, size, start;
    uint16_t kind, sections, optional;
    uint64_t base;
    if (pread(fd, dos, sizeof dos, 0) != sizeof dos || dos[0] != 'M' || dos[1] != 'Z') return 0;
    memcpy(&at, dos + 60, sizeof at);
    if (pread(fd, pe, sizeof pe, at) != sizeof pe || memcmp(pe, "PE\0\0", 4)) return 0;
    memcpy(&kind, pe + 4, 2);
    memcpy(&sections, pe + 6, 2);
    memcpy(&optional, pe + 20, 2);
    memcpy(&base, pe + 24 + 24, 8);
    for (int i = 0; kind == 0x8664 && i < sections; i++) {
        if (pread(fd, section, sizeof section, (off_t)at + 24 + optional + i * 40) != sizeof section) break;
        if (memcmp(section, ".text\0\0", 8)) continue;
        memcpy(&size, section + 8, 4);
        memcpy(&start, section + 12, 4);
        *code = base + start;
        *end = *code + size;
        break;
    }
    return kind;
}

// The path as the disk spells it, whatever case or links were used to get there.
static int spelled(const char *path, char out[MAXPATHLEN], int *file) {
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return 0;
    int ok = fcntl(fd, F_GETPATH, out) == 0;
    if (file && ok) *file = fd; else close(fd);
    return ok;
}

static int chosen(const char *program, const char *list) {
    FILE *f = fopen(list, "re");
    if (!f) return 0;
    char line[MAXPATHLEN + 2], folder[MAXPATHLEN];
    int found = 0;
    while (!found && fgets(line, sizeof line, f)) {
        line[strcspn(line, "\n")] = 0;
        if (!line[0] || !spelled(line, folder, NULL)) continue;
        size_t n = strlen(folder);
        found = n > 1 && !strncmp(program, folder, n) && program[n] == '/';
    }
    fclose(f);
    return found;
}

// Returns only if it cannot be done.
static void start_aoe2(int fd, const char *program, const char *folder, char **argv) {
    char list[MAXPATHLEN], wine[MAXPATHLEN], loader[MAXPATHLEN], sidecar[MAXPATHLEN], plugins[MAXPATHLEN], number[24];
    const char *name = strrchr(program, '/');
    uint64_t code = 0, end = 0;
    // Set already: this is the second start. A program the game itself starts needs none of it.
    if (!name || strcasecmp(name + 1, "AoE2DE_s.exe") || getenv("AOE2_SOFTFAULT")) return;
    if (snprintf(list, sizeof list, "%s/aoe2.txt", folder) >= (int)sizeof list
        || snprintf(wine, sizeof wine, "%s/engine/aoe2/Wine/bin/wine", folder) >= (int)sizeof wine
        || snprintf(loader, sizeof loader, "%s/engine/aoe2/Wine/lib/wine/x86_64-unix/wine", folder) >= (int)sizeof loader
        || snprintf(sidecar, sizeof sidecar, "%s/softfault", folder) >= (int)sizeof sidecar
        || snprintf(plugins, sizeof plugins, "%s/engine/aoe2/gstreamer.bin", folder) >= (int)sizeof plugins) return;
    if (access(wine, X_OK) || access(loader, X_OK) || access(sidecar, X_OK)) return;
    if (machine(fd, &code, &end) != 0x8664 || !code || !chosen(program, list)) return;

    const char *old = getenv("WINELOADER"), *list_before = getenv(PLUGINS);
    char *before = old ? strdup(old) : NULL, *plugins_before = list_before ? strdup(list_before) : NULL;
    setenv("WINELOADER", wine, 1);
    setenv(PLUGINS, plugins, 1);
    setenv("AOELAB_SIDECAR_PATH", sidecar, 1);
    setenv("AOE2_SOFTFAULT", "1", 1);
    snprintf(number, sizeof number, "0x%llx", code);
    setenv("AOE_SOFTFAULT_PC", number, 1);
    snprintf(number, sizeof number, "0x%llx", end);
    setenv("AOE_SOFTFAULT_END", number, 1);
    execv(loader, argv);
    for (const char **v = (const char *[]){"AOELAB_SIDECAR_PATH", "AOE2_SOFTFAULT", "AOE_SOFTFAULT_PC", "AOE_SOFTFAULT_END", NULL}; *v; v++) unsetenv(*v);
    if (before) setenv("WINELOADER", before, 1); else unsetenv("WINELOADER");
    if (plugins_before) setenv(PLUGINS, plugins_before, 1); else unsetenv(PLUGINS);
    free(before);
    free(plugins_before);
}

// Returns only if it cannot be done, or is done already.
static void start_d3dmetal(int fd, const char *program, const char *folder, char **argv) {
    char list[MAXPATHLEN], wine[MAXPATHLEN], loader[MAXPATHLEN], shared[MAXPATHLEN], plugins[MAXPATHLEN], order[2048];
    uint64_t code, end;
    if (getenv(METAL)) return;
    if (snprintf(list, sizeof list, "%s/d3dmetal.txt", folder) >= (int)sizeof list
        || snprintf(wine, sizeof wine, "%s/engine/d3dmetal/Wine/bin/wine", folder) >= (int)sizeof wine
        || snprintf(loader, sizeof loader, "%s/engine/d3dmetal/Wine/lib/wine/x86_64-unix/wine", folder) >= (int)sizeof loader
        || snprintf(shared, sizeof shared, "%s/engine/d3dmetal/Wine/lib/external/libd3dshared.dylib", folder) >= (int)sizeof shared
        || snprintf(plugins, sizeof plugins, "%s/engine/d3dmetal/gstreamer.bin", folder) >= (int)sizeof plugins) return;
    if (access(wine, X_OK) || access(loader, X_OK) || access(shared, R_OK)) return;
    if (machine(fd, &code, &end) != 0x8664 || !chosen(program, list)) return;

    // The bottle prefers DXMT's files; this wins over the bottle.
    const char *before = getenv("WINEDLLOVERRIDES");
    if (snprintf(order, sizeof order, "%s%sdxgi,d3d10,d3d10core,d3d11,d3d12,d3d12core=b", before ? before : "", before && *before ? ";" : "") >= (int)sizeof order) return;
    const char *names[] = {"WINELOADER", "WINEDLLOVERRIDES", "CX_APPLEGPTK_LIBD3DSHARED_PATH", PLUGINS, METAL}, *values[] = {wine, order, shared, plugins, "1"};
    enum { count = sizeof names / sizeof *names };
    char *old[count];
    for (int i = 0; i < count; i++) {
        const char *value = getenv(names[i]);
        old[i] = value ? strdup(value) : NULL;
        setenv(names[i], values[i], 1);
    }
    execv(loader, argv);
    for (int i = 0; i < count; i++) {
        if (old[i]) setenv(names[i], old[i], 1); else unsetenv(names[i]);
        free(old[i]);
    }
}

static void start(int argc, char **argv) {
    const char *mark = getenv(MARK), *prefix = getenv("WINEPREFIX"), *loader = "x86_64-unix/wine";
    if (mark) {
        int again = atoi(mark) == getpid();
        unsetenv(MARK);
        if (again) return;
    }
    size_t n = argc > 1 ? strlen(argv[0]) : 0, l = strlen(loader);
    if (!prefix || n < l || strcmp(argv[0] + n - l, loader)) return;
    const char *windows = argv[1];
    if (!isalpha((unsigned char)windows[0]) || windows[1] != ':') return;

    Dl_info me;
    char list[MAXPATHLEN], sidecar[MAXPATHLEN], path[MAXPATHLEN], program[MAXPATHLEN], pid[16];
    if (!dladdr((void *)start, &me) || !strrchr(me.dli_fname, '/')) return;
    int folder = (int)(strrchr(me.dli_fname, '/') - me.dli_fname);
    if (snprintf(list, sizeof list, "%.*s/x87.txt", folder, me.dli_fname) >= (int)sizeof list
        || snprintf(sidecar, sizeof sidecar, "%.*s/x87sidecar", folder, me.dli_fname) >= (int)sizeof sidecar
        || snprintf(path, sizeof path, "%s/dosdevices/%c:%s", prefix, tolower((unsigned char)windows[0]), windows + 2) >= (int)sizeof path) return;
    for (char *p = path + strlen(prefix); *p; p++) if (*p == '\\') *p = '/';
    int fd;
    if (!spelled(path, program, &fd)) return;
    char root[MAXPATHLEN];
    snprintf(root, sizeof root, "%.*s", folder, me.dli_fname);
    start_aoe2(fd, program, root, argv);
    start_d3dmetal(fd, program, root, argv);
    uint64_t code, end;
    int wanted = !access(sidecar, X_OK) && machine(fd, &code, &end) == 0x14c && chosen(program, list);
    close(fd);
    if (!wanted) return;

    char **args = calloc((size_t)argc + 3, sizeof *args);
    if (!args) return;
    args[0] = sidecar;
    args[1] = "--cooperative";
    memcpy(args + 2, argv, (size_t)argc * sizeof *args);
    snprintf(pid, sizeof pid, "%d", getpid());
    setenv(MARK, pid, 1);
    execv(sidecar, args);
    unsetenv(MARK);
    free(args);
}

__attribute__((constructor)) static void loaded(int argc, char **argv) {
    list_plugins();
    start(argc, argv);
    // The changed ntdll does it itself, and later.
    if (!getenv("AOE2_SOFTFAULT")) x87_coop_handshake();
    // Rosetta has read this by now; programs the game starts may keep their stored translations.
    unsetenv("ROSETTA_DISABLE_AOT");
}
