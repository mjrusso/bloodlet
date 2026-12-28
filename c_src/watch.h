static void close_watched(ErlNifEnv *env, void *object, ErlNifEvent fd, int is_direct_call) {
    (void)env, (void)object, (void)is_direct_call;
    close(fd);
}

static bool stop_watching(ErlNifEnv *env, struct bloodlet_Resource *resource) {
    if (resource->watched < 0) return true;
    int status = enif_select(env, resource->watched, ERL_NIF_SELECT_STOP, resource, NULL, enif_make_atom(env, "undefined"));
    // Only the stop callback can close an fd accepted by enif_select.
    if (status < 0 || !(status & (ERL_NIF_SELECT_STOP_CALLED | ERL_NIF_SELECT_STOP_SCHEDULED))) return false;
    resource->watched = -1;
    enif_demonitor_process(env, resource, &resource->monitor);
    return true;
}

static void owner_down(ErlNifEnv *env, void *object, ErlNifPid *pid, ErlNifMonitor *monitor) {
    struct bloodlet_Resource *resource = object;
    (void)pid;
    pthread_mutex_lock(&resource->watch_mutex);
    if (resource->watched >= 0 && enif_compare_monitors(monitor, &resource->monitor) == 0 &&
        !stop_watching(env, resource))
        enif_fprintf(stderr, "Bloodlet: failed to stop watching fd %d on process exit\n", resource->watched);
    pthread_mutex_unlock(&resource->watch_mutex);
}

static bool watch(ErlNifEnv *env, struct bloodlet_Resource *resource, int fd, enum ErlNifSelectFlags mode) {
    ErlNifPid self;
    ERL_NIF_TERM ref = enif_make_atom(env, "undefined");
    if (!enif_self(env, &self)) return false;
    // A DOWN message can reach the next owner before the old monitor callback runs.
    if (resource->watched >= 0 && enif_compare_pids(&self, &resource->owner) != 0) {
        if (enif_is_process_alive(env, &resource->owner) || !stop_watching(env, resource)) return false;
    }
    if (resource->watched >= 0)
        return enif_select(env, resource->watched, mode, resource, &self, ref) >= 0;

    int copy = fcntl(fd, F_DUPFD_CLOEXEC, 0);
    if (copy < 0) return false;
    ErlNifMonitor monitor;
    if (enif_monitor_process(env, resource, &self, &monitor) == 0) {
        if (enif_select(env, copy, mode, resource, &self, ref) >= 0) {
            resource->watched = copy;
            resource->monitor = monitor;
            resource->owner = self;
            return true;
        }
        enif_demonitor_process(env, resource, &monitor);
    }
    close(copy);
    return false;
}

void bloodlet_env_notify(struct bloodlet_Env *call, struct bloodlet_Resource *resource, int32_t fd, uint8_t writable) {
    pthread_mutex_lock(&resource->watch_mutex);
    bool ok = watch(call->env, resource, fd, writable ? ERL_NIF_SELECT_WRITE : ERL_NIF_SELECT_READ);
    pthread_mutex_unlock(&resource->watch_mutex);
    if (!ok) REFUSE(call, "can't watch the file descriptor");
}

void bloodlet_env_stop_notifying(struct bloodlet_Env *call, struct bloodlet_Resource *resource) {
    pthread_mutex_lock(&resource->watch_mutex);
    bool ok = stop_watching(call->env, resource);
    pthread_mutex_unlock(&resource->watch_mutex);
    if (!ok) REFUSE(call, "can't stop watching the file descriptor");
}
