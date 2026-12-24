// SPDX-License-Identifier: GPL-2.0-or-later
//
// Added for Orbe (2026-12-24); not part of Kernarium.
//
// Stands in for the engine in the application's own tests, which run in the Simulator without Android ("prepare.py
// --tests" compiles it). It has the engine's table and answers as Kernarium/Runtime/KernariumRuntime.mm does while no
// guest runs, so that a start gets as far as the engine. It has no Linux, no graphics, no sound and no camera, and
// starts nothing. It never goes into an app: make-ipa.py puts the official frameworks there.
//
// It keeps two things a test can ask for: the port forwards a stopped network holds, by the engine's own rules, and
// the starts it was asked for (StartRequestTests).

#include "KernariumRuntime.h"

#include <errno.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>

#ifndef ORBE_KERNEL
#error "the release of the official engine's kernel, which prepare.py reads from it"
#endif

#define EXPORT __attribute__((visibility("default"), used))
#define COUNT(array) (sizeof(array) / sizeof(*(array)))

// The application reads its kernel's name in the framework's file (PackagedKernel.swift).
EXPORT const char orbe_stand_in_kernel[] = "Linux version " ORBE_KERNEL " (the name alone: no kernel is here)";

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

// ---- the start ----

// The last starts asked for, each with the kernel's words in its release's folder: the engine reads them as a run
// begins, and the next start may write them anew.
static struct start {
    kernarium_runtime_boot boot;
    char words[4096];
} starts[8];
static unsigned asked;

static void keep(const char **text)
{
    if (*text != NULL)
        *text = strdup(*text);
}

static void read_words(struct start *start)
{
    char path[1024];
    size_t length = 0;
    snprintf(path, sizeof(path), "%s/boot/kernel-command-line.txt", start->boot.android_release_path);
    FILE *const file = start->boot.android_release_path == NULL ? NULL : fopen(path, "r");
    if (file != NULL) {
        length = fread(start->words, 1, sizeof(start->words) - 1, file);
        fclose(file);
    }
    start->words[length] = '\0';
}

// Keeps the request and fails, as the engine does with a start it cannot make.
static int run(KernariumMetalView view, const kernarium_runtime_boot *boot)
{
    (void)view;
    if (boot == NULL || boot->struct_size != sizeof(*boot))
        return -1;
    pthread_mutex_lock(&lock);
    struct start *const kept = &starts[asked++ % COUNT(starts)];
    kernarium_runtime_boot *const start = &kept->boot;
    *start = *boot;
    read_words(kept);
    keep(&start->rootfs_path);
    keep(&start->overlay_path);
    keep(&start->android_data_disk_path);
    keep(&start->android_release_path);
    keep(&start->android_adb_public_key);
    keep(&start->android_time_zone);
    keep(&start->session_record_path);
    keep(&start->android_camera_calibration_path);
    keep(&start->android_serial_number);
    keep(&start->android_ethernet_mac);
    keep(&start->android_display_edges);
    keep(&start->image_path);
    keep(&start->image_init);
    keep(&start->data_disk_path);
    keep(&start->seed_path);
    pthread_mutex_unlock(&lock);
    fputs("the engine's stand-in starts no Android\n", stderr);
    return -1;
}

// For a test: the start that was asked for with this data disk; 0 when there is none. The texts are never freed.
EXPORT int orbe_stand_in_start(const char *data_disk, kernarium_runtime_boot *boot, const char **words)
{
    int found = 0;
    pthread_mutex_lock(&lock);
    for (size_t i = 0; i < COUNT(starts) && !found; ++i) {
        const char *const disk = starts[i].boot.android_data_disk_path;
        found = disk != NULL && strcmp(disk, data_disk) == 0;
        if (found) {
            *boot = starts[i].boot;
            *words = strdup(starts[i].words);
        }
    }
    pthread_mutex_unlock(&lock);
    return found;
}

// ---- no guest runs ----

static void nothing(void)
{
}

static int settled(kernarium_runtime_settle *settle)
{
    if (settle == NULL)
        return 0;
    if (settle->struct_size < sizeof(*settle))
        return -EINVAL;
    settle->reserved = 0;
    settle->guest_storage = KERNARIUM_RUNTIME_GUEST_STORAGE_NO_GUEST;
    settle->guest_suspension = KERNARIUM_RUNTIME_GUEST_SUSPENSION_NOT_ASKED;
    return 0;
}

static void send_touch(uint32_t slot, uint32_t x, uint32_t y, int pressed)
{
    (void)slot, (void)x, (void)y, (void)pressed;
}

static void cancel_touch(uint32_t slot)
{
    (void)slot;
}

static void send_key(uint16_t code, int pressed)
{
    (void)code, (void)pressed;
}

static void send_stylus(const kernarium_runtime_stylus_sample *sample)
{
    (void)sample;
}

static int send_console_input(const void *buffer, size_t length)
{
    (void)buffer, (void)length;
    return -ENODEV;
}

static int connect_vsock(uint32_t port, uint32_t timeout_ms)
{
    (void)port, (void)timeout_ms;
    return -ENODEV;
}

static int set_input_connected(int device, int connected)
{
    (void)connected;
    return device == KERNARIUM_RUNTIME_INPUT_KEYBOARD || device == KERNARIUM_RUNTIME_INPUT_MOUSE ? -ENODEV : -EINVAL;
}

static int send_keyboard_usage(uint32_t usage, int pressed)
{
    (void)usage, (void)pressed;
    return -ENODEV;
}

static int send_pointer(uint32_t x, uint32_t y, uint32_t buttons, int in_range)
{
    (void)x, (void)y, (void)buttons, (void)in_range;
    return -ENODEV;
}

static int send_mouse(int32_t dx, int32_t dy, uint32_t buttons, int32_t wheel, int32_t horizontal_wheel)
{
    (void)dx, (void)dy, (void)buttons, (void)wheel, (void)horizontal_wheel;
    return -ENODEV;
}

static int report_location(const kernarium_runtime_location_fix *fix)
{
    (void)fix;
    return -ENODEV;
}

static int guest_display_active(void)
{
    return -1;
}

#define NO_GUEST(name, type)                                                  \
    static int name(type *reading)                                            \
    {                                                                         \
        return reading == NULL || reading->struct_size < sizeof(*reading) ? -EINVAL : -ENODEV; \
    }
NO_GUEST(read_statistics, kernarium_runtime_statistics)
NO_GUEST(read_guest_memory, kernarium_runtime_guest_memory)
NO_GUEST(read_graphics_memory, kernarium_runtime_graphics_memory)
NO_GUEST(read_gpu_waiters, kernarium_runtime_gpu_waiters)

static int set_gpu_hold(int held)
{
    (void)held;
    return -1;
}

static int hold_gpu_when_idle(uint32_t quiet_ms, uint32_t limit_ms, kernarium_runtime_gpu_idle_hold *report)
{
    (void)quiet_ms, (void)limit_ms;
    if (report != NULL) {
        if (report->struct_size < sizeof(*report))
            return -EINVAL;
        report->outcome = KERNARIUM_RUNTIME_GPU_IDLE_NO_GUEST;
        report->waited_ms = 0;
    }
    return -1;
}

// No thread of a processor, no sound and no network: nothing changes, and 0 says so.
static int unchanged(int wanted)
{
    (void)wanted;
    return 0;
}

static int set_page_cache_trimming(int enabled)
{
    (void)enabled;
    return -1;
}

// ---- what is remembered for the next guest, and here for none ----

static int set_frame_sink(kernarium_runtime_frame_sink sink, void *context, uint32_t width, uint32_t rate)
{
    (void)context;
    return sink != NULL && (width == 0 || rate == 0) ? -EINVAL : 0;
}

static void set_console_output_callback(kernarium_runtime_console_output_callback callback, void *context)
{
    (void)callback, (void)context;
}

static void set_restart_callback(kernarium_runtime_restart_callback callback, void *context)
{
    (void)callback, (void)context;
}

static void set_location_receiver_callback(kernarium_runtime_location_receiver_callback callback, void *context)
{
    (void)callback, (void)context;
}

static void set_input_status_callback(kernarium_runtime_input_status_callback callback, void *context)
{
    (void)callback, (void)context;
}

static void set_memory_pressure_callback(kernarium_runtime_memory_pressure_callback callback, void *context)
{
    (void)callback, (void)context;
}

static void set_audio_activity_callback(kernarium_runtime_audio_activity_callback callback, void *context)
{
    (void)callback, (void)context;
}

// The state in force is told to a new callback at once.
static void set_camera_state_callback(kernarium_runtime_camera_state_callback callback, void *context)
{
    if (callback != NULL)
        callback(context, KERNARIUM_RUNTIME_CAMERA_STATE_IDLE);
}

static int set_camera_rotation(uint32_t degrees)
{
    return degrees < 360 && degrees % 90 == 0 ? 0 : -EINVAL;
}

// The application asks iOS for the microphone, and nothing has asked here.
static int set_microphone(int enabled)
{
    return enabled ? KERNARIUM_RUNTIME_MICROPHONE_UNASKED : KERNARIUM_RUNTIME_MICROPHONE_OFF;
}

static int set_network_notice(int notice)
{
    return notice >= KERNARIUM_RUNTIME_NETWORK_NOTICE_NONE && notice <= KERNARIUM_RUNTIME_NETWORK_NOTICE_WIFI_DENIED
        ? 0 : -EINVAL;
}

static int get_audio_activity(int *stream, int *silence)
{
    if (stream == NULL || silence == NULL)
        return -EINVAL;
    *stream = KERNARIUM_RUNTIME_AUDIO_EVENT_RELEASED;
    *silence = KERNARIUM_RUNTIME_AUDIO_EVENT_SOUND;
    return 0;
}

static int set_audio_background(int mode)
{
    return mode >= KERNARIUM_RUNTIME_AUDIO_BACKGROUND_FRONT && mode <= KERNARIUM_RUNTIME_AUDIO_BACKGROUND_MEDIA
        ? 0 : -EINVAL;
}

static int set_audio_cushion(uint32_t milliseconds)
{
    return milliseconds > KERNARIUM_RUNTIME_AUDIO_CUSHION_MAXIMUM_MS ? -EINVAL : 0;
}

static int audio_cushion_command(int command)
{
    return command >= KERNARIUM_RUNTIME_AUDIO_CUSHION_HOLD && command <= KERNARIUM_RUNTIME_AUDIO_CUSHION_FLUSH
        ? 0 : -EINVAL;
}

// The engine also judges the text. This has no copy of that rule.
static int set_android_display_edges(const char *value)
{
    (void)value;
    return 0;
}

static void set_memory_planning_limit(uint64_t bytes)
{
    (void)bytes;
}

// ---- plans ----

// The Simulator states no limit of memory, so the budget is the guest's own (darwin/platform/gpu_budget.hpp).
static int plan_gpu_budget(uint32_t memory, uint32_t processors, uint32_t application, uint32_t engine,
    uint32_t headroom, kernarium_runtime_gpu_budget *plan)
{
    if (plan == NULL || plan->struct_size < sizeof(*plan) || memory == 0 || processors == 0)
        return -1;
    const uint32_t size = plan->struct_size;
    const uint64_t mebibyte = 1 << 20;
    *plan = (kernarium_runtime_gpu_budget) {
        .struct_size = size,
        .budget_bytes = memory * mebibyte,
        .available_bytes = memory * mebibyte,
        .guest_memory_bytes = memory * mebibyte,
        .engine_bytes = engine * mebibyte,
        .application_bytes = application * mebibyte,
        .headroom_bytes = headroom * mebibyte,
    };
    return 0;
}

// The cameras could not be discovered: the application then takes its own ceiling.
static int plan_camera_reserve(uint32_t budget, const char *calibration, kernarium_runtime_camera_reserve *reserve)
{
    (void)budget, (void)calibration;
    if (reserve == NULL || reserve->struct_size < sizeof(*reserve))
        return -1;
    reserve->reserve_mib = 0;
    reserve->basis = KERNARIUM_RUNTIME_CAMERA_RESERVE_CEILING;
    return 0;
}

static int prepare_jit(int enable, uint32_t memory, uint32_t processors)
{
    if (!enable)
        return KERNARIUM_RUNTIME_JIT_DISABLED;
    return memory == 0 || processors == 0 ? KERNARIUM_RUNTIME_JIT_FAILED : KERNARIUM_RUNTIME_JIT_UNSUPPORTED;
}

static int jit_matches_prepared(uint32_t memory, uint32_t processors)
{
    (void)memory, (void)processors;
    return 0;
}

// ---- the port forwards of a stopped network (storeOfflineForward in KernariumRuntime.mm) ----

static kernarium_runtime_port_forward saved[KERNARIUM_RUNTIME_PORT_FORWARD_LIMIT];

static int same(const kernarium_runtime_port_forward *a, const kernarium_runtime_port_forward *b)
{
    return a->id == b->id && a->host_port == b->host_port && a->guest_port == b->guest_port
        && a->protocols == b->protocols && a->enabled == b->enabled && a->external == b->external;
}

static int store(const kernarium_runtime_port_forward *before, const kernarium_runtime_port_forward *after)
{
    const uint8_t tcp = KERNARIUM_RUNTIME_PORT_FORWARD_TCP, udp = KERNARIUM_RUNTIME_PORT_FORWARD_UDP;
    size_t slot = 0;
    while (slot < COUNT(saved) && saved[slot].id != before->id)
        ++slot;
    if (slot == COUNT(saved))
        return before->id == 0 ? -ENOSPC : -ESTALE;
    if (before->id != 0 && !same(&saved[slot], before))
        return -ESTALE;
    if (after->id != 0) {
        if ((before->id != 0 && before->id != after->id) || after->host_port == 0 || after->guest_port == 0
            || after->protocols == 0 || (after->protocols & ~(tcp | udp)) != 0 || after->enabled > 1
            || after->external > 1 || (after->host_port == 5555 && (after->protocols & tcp)))
            return -EINVAL;
        for (size_t i = 0; i < COUNT(saved); ++i) {
            const kernarium_runtime_port_forward *other = &saved[i];
            if (other->id == 0 || other->id == before->id)
                continue;
            if (other->id == after->id)
                return -EEXIST;
            const uint8_t both = other->protocols & after->protocols;
            if (both != 0 && (other->host_port == after->host_port
                    || ((both & udp) && other->guest_port == after->guest_port)))
                return -EADDRINUSE;
        }
    }
    saved[slot] = *after;
    return 0;
}

static int set_port_forwards(const kernarium_runtime_port_forward *before, const kernarium_runtime_port_forward *after,
    kernarium_runtime_port_forward_state *detail)
{
    const kernarium_runtime_port_forward none = { 0 };
    if ((before == NULL && after == NULL) || (before != NULL && before->id == 0) || (after != NULL && after->id == 0))
        return -EINVAL;
    if (before == NULL)
        before = &none;
    if (after == NULL)
        after = &none;
    pthread_mutex_lock(&lock);
    const int result = store(before, after);
    pthread_mutex_unlock(&lock);
    if (detail != NULL)
        *detail = (kernarium_runtime_port_forward_state) { .forward = *after, .error = -result };
    return result;
}

static int port_forward_states(kernarium_runtime_port_forward_state *states, size_t capacity)
{
    if (states == NULL && capacity != 0)
        return -EINVAL;
    size_t count = 0;
    pthread_mutex_lock(&lock);
    for (size_t i = 0; i < COUNT(saved); ++i) {
        if (saved[i].id == 0)
            continue;
        if (count < capacity)
            states[count] = (kernarium_runtime_port_forward_state) { .forward = saved[i] };
        ++count;
    }
    pthread_mutex_unlock(&lock);
    return (int)count;
}

static int check_port_forwards(void)
{
    return 0;
}

// ---- the table ----

EXPORT const kernarium_runtime_api *kernarium_runtime_get_api_v28(void)
{
    static const kernarium_runtime_api api = {
        .abi_version = KERNARIUM_RUNTIME_API_VERSION,
        .struct_size = sizeof(kernarium_runtime_api),
        .guest_page_size = 4096,
        .guest_flavor = KERNARIUM_RUNTIME_GUEST_ANDROID,
        .run = run,
        .request_stop = nothing,
        .sync = settled,
        .quiesce = settled,
        .resume = nothing,
        .send_touch = send_touch,
        .send_key = send_key,
        .set_console_output_callback = set_console_output_callback,
        .send_console_input = send_console_input,
        .set_gpu_hold = set_gpu_hold,
        .set_frame_sink = set_frame_sink,
        .set_background_throttle = unchanged,
        .set_page_cache_trimming = set_page_cache_trimming,
        .set_microphone = set_microphone,
        .set_restart_callback = set_restart_callback,
        .guest_display_active = guest_display_active,
        .plan_gpu_budget = plan_gpu_budget,
        .connect_vsock = connect_vsock,
        .read_statistics = read_statistics,
        .read_guest_memory = read_guest_memory,
        .cancel_touch = cancel_touch,
        .quiesce_resident = settled,
        .read_graphics_memory = read_graphics_memory,
        .prepare_jit = prepare_jit,
        .set_location_receiver_callback = set_location_receiver_callback,
        .report_location = report_location,
        .set_input_connected = set_input_connected,
        .send_keyboard_usage = send_keyboard_usage,
        .send_pointer = send_pointer,
        .send_mouse = send_mouse,
        .set_input_status_callback = set_input_status_callback,
        .wake_for_input = nothing,
        .set_network_notice = set_network_notice,
        .set_camera_state_callback = set_camera_state_callback,
        .set_camera_rotation = set_camera_rotation,
        .plan_camera_reserve = plan_camera_reserve,
        .set_memory_pressure_callback = set_memory_pressure_callback,
        .set_audio_activity_callback = set_audio_activity_callback,
        .set_audio_background = set_audio_background,
        .get_audio_activity = get_audio_activity,
        .jit_matches_prepared = jit_matches_prepared,
        .hold_gpu_when_idle = hold_gpu_when_idle,
        .set_android_display_edges = set_android_display_edges,
        .set_background_qos = unchanged,
        .set_audio_media_paused = unchanged,
        .read_gpu_waiters = read_gpu_waiters,
        .set_audio_cushion = set_audio_cushion,
        .audio_cushion_command = audio_cushion_command,
        .send_stylus = send_stylus,
        .set_memory_planning_limit = set_memory_planning_limit,
        .set_port_forwards = set_port_forwards,
        .enable_port_forwarding = unchanged,
        .port_forward_states = port_forward_states,
        .check_port_forwards = check_port_forwards,
    };
    return &api;
}
