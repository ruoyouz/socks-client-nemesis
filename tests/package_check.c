// Validate both installation files with the upstream NEMESIS parsers.
#include "nemesis.h"
#include <assert.h>

// Fail if the archive reader tries to extract files during validation.
int mkdir_p(const char *p, mode_t mode) { abort(); }
int read_file(const char *p, char *b, size_t n) {
    FILE *f = fopen(p, "rb");
    if (!f) return -1;
    size_t len = fread(b, 1, n - 1, f);
    b[len] = 0;
    fclose(f);
    return (int)len;
}

static ini_file descriptor(const char *zip) {
    char text[32768];
    ini_file ini;
    assert(zip_extract_file(zip, "NEMESIS.data", text, sizeof(text)) == 0);
    assert(ini_load_mem(&ini, text) == 0);
    return ini;
}

int main(int argc, char **argv) {
    assert(argc == 3);
    const char *path = argv[1];
    ini_file install;
    ini_file pkg = descriptor(path);
    pkg_meta m;
    char reason[1024];
    assert(!ini_load(&install, argv[2]));
    assert(!strcmp(ini_get(&install, "nemesis", "type"), "install"));
    assert(!strcmp(ini_get(&install, "nemesis", "path"), "network.socks5.zip"));
    assert(!meta_parse(&pkg, &m, reason, sizeof(reason)));
    assert(!meta_too_new(&m) && !meta_blacklisted(m.id, m.pkg_ver));
    assert(meta_compat(&m, "TEST.S5W_M.260507", "TEST", NULL, reason, sizeof(reason)) == COMPAT_FULL);
    assert(!zip_syswrite(path, m.meta_ver));
    assert(!strcmp(ini_get(&pkg, "app.0", "kind"), "apk"));
    assert(!strcmp(ini_get(&pkg, "service.0", "kind"), "sh"));
    assert(!strcmp(ini_get(&pkg, "service.0", "uid"), "root"));
    assert(!strcmp(ini_get(&pkg, "service.0", "mode"), "restart"));
    printf("NEMESIS %s parsed the installer and package. %s v%s, descriptor %s, syswrite=0\n",
           NEMESIS_VERSION, m.id, m.pkg_ver, m.meta_ver);
    ini_free(&pkg);
    ini_free(&install);
    return 0;
}
