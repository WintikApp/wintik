// Lets GStreamer look at its plugins ahead of time. It does so when a game shows its first video,
// and macOS checks every one of the 230 libraries as it is opened: the game shows a black screen for
// two or three minutes. Wintik starts Wine once for each engine with WINTIK_PLUGINS set to the
// GStreamer library; the list goes where GST_REGISTRY says, and no Windows program ever starts.
#include <dlfcn.h>
#include <stdlib.h>
#include <unistd.h>

void list_plugins(void) {
    const char *library = getenv("WINTIK_PLUGINS");
    if (!library) return;
    void *gst = dlopen(library, RTLD_NOW);
    int (*init)(int *, char ***, void **) = gst ? (int (*)(int *, char ***, void **))dlsym(gst, "gst_init_check") : NULL;
    _exit(init && init(NULL, NULL, NULL) ? 0 : 1);
}
