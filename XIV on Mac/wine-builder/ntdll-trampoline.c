/*
 * ntdll.so trampoline for the Wine loader inside "FINAL FANTASY XIV.app" (see make-game-bundle.sh).
 *
 * Wine's loader looks for ntdll.so in its own directory and calls its __wine_main. Inside the app
 * bundle that directory is Contents/MacOS, but ntdll must be loaded from its real location in
 * lib/wine/x86_64-unix. Wine derives all of its other paths from where ntdll.so actually is,
 * including the loader it runs for new processes. A symlink would be preferreable, but code signing rejects
 * symlinks that point outside the bundle.
 * The solution is this small library that loads the real ntdll.so 
 * and hands over to it.
 */

#include <dlfcn.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Relative to Contents/MacOS of the bundle, which lives in lib/wine. */
#define REAL_NTDLL "../../../x86_64-unix/ntdll.so"

__attribute__((visibility("default"))) void __wine_main( int argc, char *argv[] )
{
    Dl_info info;
    char path[PATH_MAX];
    const char *slash;
    void *handle;
    void (*real_main)( int, char ** );

    if (!dladdr( (void *)__wine_main, &info ) || !info.dli_fname || !(slash = strrchr( info.dli_fname, '/' )))
    {
        fprintf( stderr, "wine: ntdll trampoline cannot find its own location\n" );
        exit( 1 );
    }
    snprintf( path, sizeof(path), "%.*s/%s", (int)(slash - info.dli_fname), info.dli_fname, REAL_NTDLL );

    if (!(handle = dlopen( path, RTLD_NOW )))
    {
        fprintf( stderr, "wine: could not load ntdll.so: %s\n", dlerror() );
        exit( 1 );
    }
    if (!(real_main = (void (*)( int, char ** ))dlsym( handle, "__wine_main" )))
    {
        fprintf( stderr, "wine: __wine_main function not found in ntdll.so\n" );
        exit( 1 );
    }
    real_main( argc, argv );
    exit( 1 ); /* __wine_main does not return */
}
