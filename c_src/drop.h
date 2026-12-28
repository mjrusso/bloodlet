// Custom destructors may block on system calls. Keep a worker alive while any
// custom resources exist, so finalization only hands off a preallocated job.
struct drop_job {
    void (*drop)(uint64_t);
    uint64_t box;
    struct drop_job *next;
};

static pthread_mutex_t drop_mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t drop_ready = PTHREAD_COND_INITIALIZER;
static struct drop_job *pending;
static size_t outstanding;

static void *run_drops(void *unused) {
    (void)unused;
    pthread_mutex_lock(&drop_mutex);
    while (outstanding) {
        while (!pending) pthread_cond_wait(&drop_ready, &drop_mutex);
        struct drop_job *job = pending;
        pending = job->next;
        pthread_mutex_unlock(&drop_mutex);
        if (job->drop) job->drop(job->box);
        enif_free(job);
        pthread_mutex_lock(&drop_mutex);
        outstanding--;
    }
    pthread_mutex_unlock(&drop_mutex);
    return NULL;
}

static bool reserve_drop(void) {
    pthread_mutex_lock(&drop_mutex);
    if (!outstanding) {
        pthread_t thread;
        if (pthread_create(&thread, NULL, run_drops, NULL) != 0) {
            pthread_mutex_unlock(&drop_mutex);
            return false;
        }
        pthread_detach(thread);
    }
    outstanding++;
    pthread_mutex_unlock(&drop_mutex);
    return true;
}

static void enqueue_drop(struct drop_job *job) {
    pthread_mutex_lock(&drop_mutex);
    job->next = pending;
    pending = job;
    pthread_cond_signal(&drop_ready);
    pthread_mutex_unlock(&drop_mutex);
}
