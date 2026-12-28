struct bloodlet_Resource {
    uint64_t box;
    void (*drop)(uint64_t box);
    struct drop_job *job;
    // The value lock can be held across a dirty NIF. Process exit only takes the watch lock.
    pthread_mutex_t mutex;
    pthread_mutex_t watch_mutex;
    // A duplicate of the descriptor passed to bloodlet_env_notify. It must stay open until the
    // BEAM calls close_watched, even if Blood closes the original.
    int watched;
    // The monitor and owner are valid only while watched >= 0.
    ErlNifMonitor monitor;
    ErlNifPid owner;
    enum { READY, IN_USE, LOST } state;
    enum { ACCEPTED, MISMATCH, ALREADY_IN_USE, WAS_LOST } refusal;
};

static ErlNifResourceType *resource_type;

static void drop_resource(ErlNifEnv *env, void *object) {
    struct bloodlet_Resource *resource = object;
    (void)env;
    if (!resource->drop) return;
    if (resource->job) {
        if (resource->state != READY) resource->job->drop = NULL;
        enqueue_drop(resource->job);
    } else if (resource->state == READY) {
        resource->drop(resource->box);
    }
    pthread_mutex_destroy(&resource->watch_mutex);
    pthread_mutex_destroy(&resource->mutex);
}

static ERL_NIF_TERM make_resource(struct bloodlet_Env *call, uint64_t box, void (*drop)(uint64_t), bool custom) {
    struct bloodlet_Resource *resource = enif_alloc_resource(resource_type, sizeof *resource);
    if (!resource) return 0;
    *resource = (struct bloodlet_Resource){.box = box, .watched = -1};
    ERL_NIF_TERM term = 0;
    if (pthread_mutex_init(&resource->mutex, NULL) != 0) goto release;
    if (pthread_mutex_init(&resource->watch_mutex, NULL) != 0) goto destroy_mutex;
    if (custom) {
        struct drop_job *job = enif_alloc(sizeof *job);
        if (!job || !reserve_drop()) {
            if (job) enif_free(job);
            pthread_mutex_destroy(&resource->watch_mutex);
            goto destroy_mutex;
        }
        *job = (struct drop_job){.drop = drop, .box = box};
        resource->job = job;
    }

    // Assigning drop transfers ownership of the box and locks to the destructor.
    resource->drop = drop;
    term = enif_make_resource(call->env, resource);
    goto release;

destroy_mutex:
    pthread_mutex_destroy(&resource->mutex);
release:
    enif_release_resource(resource);
    return term;
}

ERL_NIF_TERM bloodlet_env_resource(struct bloodlet_Env *call, uint64_t box, void (*drop)(uint64_t)) {
    ERL_NIF_TERM term = make_resource(call, box, drop, false);
    if (term) return term;
    drop(box);
    static const char message[] = "can't allocate a resource";
    return refuse(call, "Elixir.Bloodlet.Error", message, sizeof message - 1);
}

ERL_NIF_TERM bloodlet_env_resource_with(struct bloodlet_Env *call, uint64_t box, void (*drop)(uint64_t)) {
    return make_resource(call, box, drop, true);
}

uint64_t bloodlet_resource_enter(struct bloodlet_Resource *resource) {
    if (resource->state == READY) {
        resource->state = IN_USE;
        return resource->box;
    }
    resource->refusal = resource->state == LOST ? WAS_LOST : ALREADY_IN_USE;
    return 0;
}

void bloodlet_resource_leave(struct bloodlet_Resource *resource) {
    resource->state = READY;
}

void bloodlet_resource_mismatch(struct bloodlet_Resource *resource) {
    resource->state = READY;
    resource->refusal = MISMATCH;
}

// Acquire locks in address order to prevent deadlocks. Arguments can alias the same resource.
static inline bool lock(struct bloodlet_Resource **resources, size_t count) {
    for (size_t i = 1; i < count; i++) {
        struct bloodlet_Resource *next = resources[i];
        size_t j = i;
        for (; j > 0 && (uintptr_t)resources[j - 1] > (uintptr_t)next; j--) resources[j] = resources[j - 1];
        resources[j] = next;
    }
    for (size_t i = 0; i < count; i++) {
        if (i > 0 && resources[i] == resources[i - 1]) continue;
        if (pthread_mutex_trylock(&resources[i]->mutex) == 0) continue;
        if (enif_thread_type() != ERL_NIF_THR_NORMAL_SCHEDULER) {
            pthread_mutex_lock(&resources[i]->mutex);
            continue;
        }
        for (size_t j = 0; j < i; j++)
            if (j == 0 || resources[j] != resources[j - 1]) pthread_mutex_unlock(&resources[j]->mutex);
        return false;
    }
    return true;
}

// A trap skips resource_leave. Mark any resource still in use as lost.
static inline ERL_NIF_TERM unlock(ErlNifEnv *env, struct bloodlet_Resource **resources, size_t count) {
    int refusal = ACCEPTED;
    for (size_t i = 0; i < count; i++) {
        if (i > 0 && resources[i] == resources[i - 1]) continue;
        if (resources[i]->refusal != ACCEPTED) refusal = resources[i]->refusal;
        resources[i]->refusal = ACCEPTED;
        if (resources[i]->state == IN_USE) resources[i]->state = LOST;
        pthread_mutex_unlock(&resources[i]->mutex);
    }
    if (refusal == ACCEPTED) return 0;
    const char *message = refusal == MISMATCH ? "resource type mismatch"
                          : refusal == ALREADY_IN_USE ? "cannot nest Resource.with calls on the same resource"
                                                      : "resource unavailable after a previous trap in Resource.with";
    return exception(env, refusal == MISMATCH ? "Elixir.ArgumentError" : "Elixir.Bloodlet.Error", message, strlen(message));
}

static inline bool get_resource(struct bloodlet_Env *call, ERL_NIF_TERM term, struct bloodlet_Resource **resource) {
    if (!enif_get_resource(call->env, term, resource_type, (void **)resource)) return false;
    call->resources[call->resource_count++] = *resource;
    return true;
}

static inline bool begin(struct bloodlet_Env *call) {
    return lock(call->resources, call->resource_count);
}

static inline void end(struct bloodlet_Env *call) {
    call->refusal = unlock(call->env, call->resources, call->resource_count);
}
