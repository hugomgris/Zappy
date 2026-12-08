#include "vendor/unity.h"
#include "game.h"
#include "time_api.h"
#include "log.h"
#include "config_file.h"
#include <cJSON.h>
#include <stdarg.h>
#include <string.h>

/* ---- Link-seam stubs for log.c, time_api.c, config_file.c, server.c ---- */
void log_msg(log_level level, const char *fmt, ...) { (void)level; (void)fmt; }

static time_api g_fake_time = { .t = 100, .current_time_units = 0 };
time_api *time_api_get_local(void) { return &g_fake_time; }
void time_api_pause(time_api *api) { (void)api; }
int time_api_update_t(time_api *api, int t) { (void)api; (void)t; return 0; }
int time_api_schedule_client_event(time_api *api, event_buffer *b, int d,
    int (*cb)(void *, void *), void *data, void *arg)
{
    (void)api; (void)b; (void)d; (void)cb; (void)data; (void)arg;
    return 0;
}
int time_api_schedule_client_event_front(time_api *api, event_buffer *b, int d,
    int (*cb)(void *, void *), void *data, void *arg)
{
    (void)api; (void)b; (void)d; (void)cb; (void)data; (void)arg;
    return 0;
}
int time_api_process_client_events(time_api *api, event_buffer *b) { (void)api; (void)b; return 0; }
int time_api_schedule_single_event(time_api *api, event *e, int d,
    int (*cb)(void *, void *), void *data, void *arg)
{
    (void)api; (void)e; (void)d; (void)cb; (void)data; (void)arg;
    return 0;
}
int time_api_process_single_event(time_api *api, event *e) { (void)api; (void)e; return 0; }

void parse_set_life_unit(int *dst) { *dst = 126; }
void parse_set_start_life_units(int *dst) { *dst = 10; }
void parse_set_initial_density(spawn_ctx *dst) { memset(dst, 0, sizeof(*dst)); }
void parse_set_commands_delay(command cmds[MAX_COMMANDS]) { (void)cmds; }
void parse_set_nb_clients(int *dst) { *dst = 4; }
void parse_set_respawn_context(spawn_ctx *dst) { memset(dst, 0, sizeof(*dst)); }
bool parse_respawn_resources(void) { return false; }

/* Recording seam for server response functions */
static int  g_last_msg_fd;
static char g_last_msg_cmd[32];
static char g_last_msg_arg[128];
static char g_last_msg_status[32];
static int  g_msg_count;

int server_create_response_msg(int fd, char *cmd, char *arg, char *status)
{
    g_last_msg_fd = fd;
    snprintf(g_last_msg_cmd, sizeof(g_last_msg_cmd), "%s", cmd ? cmd : "");
    snprintf(g_last_msg_arg, sizeof(g_last_msg_arg), "%s", arg ? arg : "");
    snprintf(g_last_msg_status, sizeof(g_last_msg_status), "%s", status ? status : "");
    g_msg_count++;
    return 0;
}

int server_create_response_to_command(int fd, char *cmd, char *arg, char *status)
{
    (void)fd; (void)cmd; (void)arg; (void)status;
    return 0;
}

int server_send(int fd, char *msg) { (void)fd; (void)msg; return 0; }
int server_send_json(int fd, void *json) { (void)fd; (void)json; return 0; }
int server_remove_client(int fd) { (void)fd; return 0; }
void server_notify_observers_broadcast(cJSON *notification) { (void)notification; }

#include "../../server/srcs/game/game.c"

void setUp(void)
{
    g_msg_count = 0;
    g_last_msg_fd = -1;
    g_last_msg_cmd[0] = '\0';
    g_last_msg_arg[0] = '\0';
    g_last_msg_status[0] = '\0';
}

void tearDown(void) {}

void test_same_tile_returns_zero_for_all_orientations(void)
{
    for (int dir = NORTH; dir <= WEST; dir++)
        TEST_ASSERT_EQUAL_INT(0, compute_broadcast_direction(4, 4, dir, 4, 4, 10, 10));
}

void test_current_numbering_is_clockwise_CHARACTERIZATION(void)
{
    /* CHARACTERIZATION TEST: it pins what the code does TODAY, not what is right.
     * compute_broadcast_direction() numbers CLOCKWISE (1 front, 2 front-right, 3 right, ...).
     * The subject (II.7) numbers COUNTER-CLOCKWISE (3 = left, 7 = right): the next test holds
     * the subject's values and is ignored until S10 fixes the function and flips both.
     * Listener at (5, 5) facing NORTH on a 10x10 map. */
    TEST_ASSERT_EQUAL_INT(1, compute_broadcast_direction(5, 5, NORTH, 5, 4, 10, 10)); /* N  (front) */
    TEST_ASSERT_EQUAL_INT(2, compute_broadcast_direction(5, 5, NORTH, 6, 4, 10, 10)); /* NE (front-right) */
    TEST_ASSERT_EQUAL_INT(3, compute_broadcast_direction(5, 5, NORTH, 6, 5, 10, 10)); /* E  (right) */
    TEST_ASSERT_EQUAL_INT(4, compute_broadcast_direction(5, 5, NORTH, 6, 6, 10, 10)); /* SE (back-right) */
    TEST_ASSERT_EQUAL_INT(5, compute_broadcast_direction(5, 5, NORTH, 5, 6, 10, 10)); /* S  (back) */
    TEST_ASSERT_EQUAL_INT(6, compute_broadcast_direction(5, 5, NORTH, 4, 6, 10, 10)); /* SW (back-left) */
    TEST_ASSERT_EQUAL_INT(7, compute_broadcast_direction(5, 5, NORTH, 4, 5, 10, 10)); /* W  (left) */
    TEST_ASSERT_EQUAL_INT(8, compute_broadcast_direction(5, 5, NORTH, 4, 4, 10, 10)); /* NW (front-left) */
}

void test_subject_numbering_is_counter_clockwise(void)
{
    TEST_IGNORE_MESSAGE("S10: server numbers clockwise (E=3, W=7), subject counter-clockwise (W=3, E=7). "
        "Delete this line when compute_broadcast_direction() is fixed, then update the characterization tests.");

    /* Subject II.7: 1 = in front, then COUNTER-CLOCKWISE: 2 front-left, 3 left, 4 back-left,
     * 5 back, 6 back-right, 7 right, 8 front-right. Listener at (5, 5) facing NORTH. */
    TEST_ASSERT_EQUAL_INT(1, compute_broadcast_direction(5, 5, NORTH, 5, 4, 10, 10)); /* front */
    TEST_ASSERT_EQUAL_INT(2, compute_broadcast_direction(5, 5, NORTH, 4, 4, 10, 10)); /* front-left */
    TEST_ASSERT_EQUAL_INT(3, compute_broadcast_direction(5, 5, NORTH, 4, 5, 10, 10)); /* left */
    TEST_ASSERT_EQUAL_INT(4, compute_broadcast_direction(5, 5, NORTH, 4, 6, 10, 10)); /* back-left */
    TEST_ASSERT_EQUAL_INT(5, compute_broadcast_direction(5, 5, NORTH, 5, 6, 10, 10)); /* back */
    TEST_ASSERT_EQUAL_INT(6, compute_broadcast_direction(5, 5, NORTH, 6, 6, 10, 10)); /* back-right */
    TEST_ASSERT_EQUAL_INT(7, compute_broadcast_direction(5, 5, NORTH, 6, 5, 10, 10)); /* right */
    TEST_ASSERT_EQUAL_INT(8, compute_broadcast_direction(5, 5, NORTH, 6, 4, 10, 10)); /* front-right */
}

void test_listener_orientation_rotates_direction_CHARACTERIZATION(void)
{
    /* Same caveat as above: left/right values (7/3) follow today's clockwise numbering and flip at S10.
     * What this test really protects is the ROTATION logic: the same emitter is front/left/back/right
     * depending on where the listener faces.
     * Emitter is due north of listener: (5, 3) vs (5, 5) */
    TEST_ASSERT_EQUAL_INT(1, compute_broadcast_direction(5, 5, NORTH, 5, 3, 10, 10)); /* front */
    TEST_ASSERT_EQUAL_INT(7, compute_broadcast_direction(5, 5, EAST,  5, 3, 10, 10)); /* left */
    TEST_ASSERT_EQUAL_INT(5, compute_broadcast_direction(5, 5, SOUTH, 5, 3, 10, 10)); /* back */
    TEST_ASSERT_EQUAL_INT(3, compute_broadcast_direction(5, 5, WEST,  5, 3, 10, 10)); /* right */
}

void test_torus_wrap_around_takes_shortest_path(void)
{
    /* Listener at x=9 facing EAST, emitter at x=0 on 10x10 map -> shortest dx is +1 (front) */
    TEST_ASSERT_EQUAL_INT(1, compute_broadcast_direction(9, 5, EAST, 0, 5, 10, 10));
    /* Listener at y=0 facing NORTH, emitter at y=9 on 10x10 map -> shortest dy is -1 (front) */
    TEST_ASSERT_EQUAL_INT(1, compute_broadcast_direction(5, 0, NORTH, 5, 9, 10, 10));
}

void test_command_broadcast_delivers_via_link_seam_and_skips_unclaimed(void)
{
    /* Receiver at (5, 6) facing NORTH hears emitter at (5, 5) straight ahead (K = 1) */
    player emitter  = { .id = 10, .pos = {5, 5}, .dir = NORTH, .to_be_claimed = false };
    player receiver = { .id = 11, .pos = {5, 6}, .dir = NORTH, .to_be_claimed = false };
    player egg      = { .id = 2,  .pos = {5, 4}, .dir = NORTH, .to_be_claimed = true  };
    /* A player whose connection is already gone (REMOVE_CLIENT marks socket_fd = -1) but who is
     * still in the world until the next tick: it must not be written to either. */
    player gone     = { .id = 12, .pos = {5, 7}, .dir = NORTH, .to_be_claimed = false };

    client c_emit = { .socket_fd = 10, .player = &emitter };
    client c_recv = { .socket_fd = 11, .player = &receiver };
    client c_egg  = { .socket_fd = -1, .player = &egg };
    client c_gone = { .socket_fd = -1, .player = &gone };
    emitter.client  = &c_emit;
    receiver.client = &c_recv;
    egg.client      = &c_egg;
    gone.client     = &c_gone;
    client *slots[4] = { &c_emit, &c_recv, &c_egg, &c_gone };

    m_server.map_x = 10;
    m_server.map_y = 10;
    m_server.clients = slots;
    m_server.client_count = 4;

    m_command_broadcast(&emitter, "rally");

    /* Emitter (K=0) + Receiver (K=1) receive messages; the unclaimed egg and the
     * disconnected player are skipped (Phase 1 fix: they used to get a send() on a bogus fd) */
    TEST_ASSERT_EQUAL_INT(2, g_msg_count);
    TEST_ASSERT_EQUAL_INT(11, g_last_msg_fd);
    TEST_ASSERT_EQUAL_STRING("message", g_last_msg_cmd);
    TEST_ASSERT_EQUAL_STRING("rally", g_last_msg_arg);
    TEST_ASSERT_EQUAL_STRING("1", g_last_msg_status);
}

int main(void)
{
    UNITY_BEGIN();
    RUN_TEST(test_same_tile_returns_zero_for_all_orientations);
    RUN_TEST(test_current_numbering_is_clockwise_CHARACTERIZATION);
    RUN_TEST(test_subject_numbering_is_counter_clockwise);
    RUN_TEST(test_listener_orientation_rotates_direction_CHARACTERIZATION);
    RUN_TEST(test_torus_wrap_around_takes_shortest_path);
    RUN_TEST(test_command_broadcast_delivers_via_link_seam_and_skips_unclaimed);
    return UNITY_END();
}
