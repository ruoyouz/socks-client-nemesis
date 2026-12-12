// Host harness for the NEMESIS archive reader, INI reader and descriptor checks.
#include "nemesis.h"
#include <assert.h>

// The test reads from archives in memory and never installs or extracts to disk.
int mkdir_p(const char *p, mode_t mode) { abort(); }
int read_file(const char *p, char *b, size_t n) { abort(); }

static ini_file descriptor(const char *zip) {
    char text[32768];
    ini_file ini;
    assert(zip_extract_file(zip, "NEMESIS.data", text, sizeof(text)) == 0);
    assert(ini_load_mem(&ini, text) == 0);
    return ini;
}

int main(void) {
    const char *path = "usb/packages/network.socks5.zip";
    ini_file usb = descriptor("network.socks5-usb.zip");
    ini_file pkg = descriptor(path);
    pkg_meta m;
    char reason[1024];
    assert(!strcmp(ini_get(&usb, "nemesis", "type"), "install"));
    assert(!strcmp(ini_get(&usb, "nemesis", "path"), path+4));
    assert(!meta_parse(&pkg, &m, reason, sizeof(reason)));
    assert(!meta_too_new(&m) && !meta_blacklisted(m.id, m.pkg_ver));
    assert(meta_compat(&m, "TEST.S5W_M.260507", "TEST", NULL, reason, sizeof(reason)) == COMPAT_FULL);
    assert(!zip_syswrite(path, m.meta_ver));
    assert(!strcmp(ini_get(&pkg, "app.0", "kind"), "apk"));
    assert(!strcmp(ini_get(&pkg, "service.0", "kind"), "sh"));
    assert(!strcmp(ini_get(&pkg, "service.0", "uid"), "root"));
    assert(!strcmp(ini_get(&pkg, "service.0", "mode"), "restart"));
    printf("NEMESIS %s parsed both archives. %s v%s, descriptor %s, syswrite=0\n",
           NEMESIS_VERSION, m.id, m.pkg_ver, m.meta_ver);
    ini_free(&pkg);
    ini_free(&usb);
    return 0;
}
