_Static_assert(sizeof(ERL_NIF_TERM) == sizeof(uint64_t), "Blood terms are 64 bits");
_Static_assert(sizeof(void *) == sizeof(uint64_t), "Blood handles are 64 bits");

static ERL_NIF_TERM exception(ErlNifEnv *env, const char *module, const void *message, size_t length) {
    ERL_NIF_TERM text, map;
    memcpy(enif_make_new_binary(env, length, &text), message, length);
    ERL_NIF_TERM keys[] = {enif_make_atom(env, "__struct__"), enif_make_atom(env, "__exception__"), enif_make_atom(env, "message")};
    ERL_NIF_TERM values[] = {enif_make_atom(env, module), enif_make_atom(env, "true"), text};
    enif_make_map_from_arrays(env, keys, values, 3, &map);
    return map;
}

static inline ERL_NIF_TERM make_double(ErlNifEnv *env, double value) {
    static const char message[] = "the NIF returned infinity or NaN";
    if (isfinite(value)) return enif_make_double(env, value);
    return enif_raise_exception(env, exception(env, "Elixir.ArgumentError", message, sizeof message - 1));
}

static inline ERL_NIF_TERM make_float(ErlNifEnv *env, float value) {
    return make_double(env, value);
}

static inline ERL_NIF_TERM make_bool(ErlNifEnv *env, bool value) {
    return enif_make_atom(env, value ? "true" : "false");
}

static inline bool get_bool(ErlNifEnv *env, ERL_NIF_TERM term, bool *value) {
    *value = enif_is_identical(term, enif_make_atom(env, "true"));
    return *value || enif_is_identical(term, enif_make_atom(env, "false"));
}

static inline bool get_double(ErlNifEnv *env, ERL_NIF_TERM term, double *value) {
    return enif_get_double(env, term, value);
}

static inline bool get_float(ErlNifEnv *env, ERL_NIF_TERM term, float *value) {
    double wide;
    if (!enif_get_double(env, term, &wide)) return false;
    *value = (float)wide;
    return isfinite(*value);
}

#define INTEGER(type, wide_type, get, make) \
    static inline bool get_##type(ErlNifEnv *env, ERL_NIF_TERM term, type *value) { \
        wide_type wide; \
        if (!get(env, term, &wide)) return false; \
        *value = (type)wide; \
        return *value == wide; \
    } \
    static inline ERL_NIF_TERM make_##type(ErlNifEnv *env, type value) { \
        return make(env, value); \
    }

INTEGER(int8_t, ErlNifSInt64, enif_get_int64, enif_make_int64)
INTEGER(int16_t, ErlNifSInt64, enif_get_int64, enif_make_int64)
INTEGER(int32_t, ErlNifSInt64, enif_get_int64, enif_make_int64)
INTEGER(int64_t, ErlNifSInt64, enif_get_int64, enif_make_int64)
INTEGER(uint8_t, ErlNifUInt64, enif_get_uint64, enif_make_uint64)
INTEGER(uint16_t, ErlNifUInt64, enif_get_uint64, enif_make_uint64)
INTEGER(uint32_t, ErlNifUInt64, enif_get_uint64, enif_make_uint64)
INTEGER(uint64_t, ErlNifUInt64, enif_get_uint64, enif_make_uint64)

// The NIF environment owns the backing binary and frees it after the call.
#define LIST(type) \
    static inline bool get_##type##_list(ErlNifEnv *env, ERL_NIF_TERM list, const type **items, size_t *length) { \
        unsigned count; \
        ERL_NIF_TERM item, binary; \
        if (!enif_get_list_length(env, list, &count)) return false; \
        type *values = (type *)enif_make_new_binary(env, count * sizeof(type), &binary); \
        for (size_t i = 0; enif_get_list_cell(env, list, &item, &list); i++) \
            if (!get_##type(env, item, &values[i])) return false; \
        *items = values; \
        *length = count; \
        return true; \
    }

LIST(bool)
LIST(double)
LIST(float)
LIST(int8_t)
LIST(int16_t)
LIST(int32_t)
LIST(int64_t)
LIST(uint16_t)
LIST(uint32_t)
LIST(uint64_t)

// One call to a NIF. `resources` has room for all of the NIF's arguments.
struct bloodlet_Env {
    ErlNifEnv *env;
    ERL_NIF_TERM error;
    bool raised;
    struct bloodlet_Resource **resources;
    size_t resource_count;
    ERL_NIF_TERM refusal;
};

// Blood can embed the result in another term before the NIF raises, so return a valid placeholder.
static ERL_NIF_TERM refuse(struct bloodlet_Env *call, const char *module, const void *message, size_t length) {
    if (!call->raised) call->error = exception(call->env, module, message, length);
    call->raised = true;
    return enif_make_atom(call->env, "nil");
}

#define REFUSE(call, message) refuse(call, "Elixir.ArgumentError", message, sizeof message - 1)

ERL_NIF_TERM bloodlet_env_raise(struct bloodlet_Env *call, const uint8_t *message, size_t length) {
    return refuse(call, "Elixir.Bloodlet.Error", message, length);
}

ERL_NIF_TERM bloodlet_env_int(struct bloodlet_Env *call, int64_t value) {
    return enif_make_int64(call->env, value);
}

ERL_NIF_TERM bloodlet_env_uint(struct bloodlet_Env *call, uint64_t value) {
    return enif_make_uint64(call->env, value);
}

ERL_NIF_TERM bloodlet_env_float(struct bloodlet_Env *call, double value) {
    if (!isfinite(value)) return REFUSE(call, "Elixir floats must be finite");
    return enif_make_double(call->env, value);
}

ERL_NIF_TERM bloodlet_env_atom(struct bloodlet_Env *call, const uint8_t *name, size_t length) {
    ERL_NIF_TERM atom;
    if (enif_make_new_atom_len(call->env, (const char *)name, length, &atom, ERL_NIF_UTF8)) return atom;
    return REFUSE(call, "an atom can't be longer than 255 characters");
}

ERL_NIF_TERM bloodlet_env_binary(struct bloodlet_Env *call, const uint8_t *data, size_t length) {
    ERL_NIF_TERM binary;
    unsigned char *target = enif_make_new_binary(call->env, length, &binary);
    if (length > 0) memcpy(target, data, length);
    return binary;
}

ERL_NIF_TERM bloodlet_env_list(struct bloodlet_Env *call, const ERL_NIF_TERM *items, size_t length) {
    if (length > UINT32_MAX) return REFUSE(call, "list too long");
    return enif_make_list_from_array(call->env, items, length);
}

ERL_NIF_TERM bloodlet_env_tuple(struct bloodlet_Env *call, const ERL_NIF_TERM *items, size_t length) {
    if (length > 0xffffff) return REFUSE(call, "tuple too long");
    return enif_make_tuple_from_array(call->env, items, length);
}

ERL_NIF_TERM bloodlet_env_map(struct bloodlet_Env *call, const ERL_NIF_TERM *keys, size_t length, const ERL_NIF_TERM *values, size_t values_length) {
    ERL_NIF_TERM map;
    if (length != values_length) return REFUSE(call, "map keys and values must have equal lengths");
    if (enif_make_map_from_arrays(call->env, (ERL_NIF_TERM *)keys, (ERL_NIF_TERM *)values, length, &map)) return map;
    return REFUSE(call, "a map can't have the same key twice");
}
