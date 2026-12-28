// The part of the generated C code that is the same for every module. Bloodlet.Glue puts it before
// the functions for the module's NIFs.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <math.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <erl_nif.h>

#include "terms.h"
#include "drop.h"
#include "resource.h"
#include "watch.h"

static inline ERL_NIF_TERM trapped(struct bloodlet_Env *call, const char *message) {
    if (call->refusal) return enif_raise_exception(call->env, call->refusal);
    if (strncmp(message, "trap: ", 6) == 0) message += 6;
    return enif_raise_exception(call->env, exception(call->env, "Elixir.Bloodlet.TrapError", message, strlen(message)));
}

// A bloodlet.Term is an ERL_NIF_TERM, which is as large as a pointer.
static inline ERL_NIF_TERM make_term(struct bloodlet_Env *call, const void *term) {
    return call->raised ? enif_raise_exception(call->env, call->error) : (ERL_NIF_TERM)term;
}

// Blood frees its memory for a thread when that thread ends, so the BEAM must not unload this
// library when it purges the module.
static int load(ErlNifEnv *env, void **data, ERL_NIF_TERM info) {
    Dl_info library;
    (void)data, (void)info;
    if (!dladdr((void *)&bloodlet_env_raise, &library)) return 1;
    if (!dlopen(library.dli_fname, RTLD_NOW | RTLD_NODELETE)) return 2;

    // NODELETE keeps this address unique to the loaded image, including across code purges.
    char name[64];
    snprintf(name, sizeof name, "bloodlet_%p", (void *)&resource_type);
    ErlNifResourceTypeInit callbacks = {.dtor = drop_resource, .stop = close_watched, .down = owner_down};
    ErlNifResourceType *type = enif_open_resource_type_x(env, name, &callbacks, ERL_NIF_RT_CREATE | ERL_NIF_RT_TAKEOVER, NULL);
    if (!type) return 3;
    if (resource_type != type) resource_type = type;
    return 0;
}

static int upgrade(ErlNifEnv *env, void **data, void **old_data, ERL_NIF_TERM info) {
    (void)old_data;
    return load(env, data, info);
}
