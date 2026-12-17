#include "vendor/unity.h"
#include "log.h"
#include "game.h"
#include "time_api.h"
#include <cJSON.h>
#include <stdarg.h>
#include <string.h>
#include <poll.h>
#include <sys/socket.h>
#include <unistd.h>

/* ---- Link-seam stubs recording what cleanup_server() tears down ---- */
static int g_killed_fds[16];
static int g_killed_count = 0;
static int g_obs_removed_fds[16];
static int g_obs_removed_count = 0;
static int g_ws_closed_fds[16];
static int g_ws_closed_count = 0;
static int g_cleanup_ssl_al_calls = 0;
static char g_ws_payload[256];

void log_msg(log_level level, const char *fmt, ...) { (void)level; (void)fmt; }
void log_net_connect(int fd, const char *remote_ip) { (void)fd; (void)remote_ip; }
void log_net_disconnect(int fd, const char *reason) { (void)fd; (void)reason; }
void log_net_frame_in(int fd, const char *payload, size_t len) { (void)fd; (void)payload; (void)len; }
void log_net_frame_out(int fd, const char *payload) { (void)fd; (void)payload; }
void log_net_send(int fd, const char *json_payload) { (void)fd; (void)json_payload; }
void log_net_recv(int fd, const char *json_payload) { (void)fd; (void)json_payload; }
void log_cmd_received(int fd, const char *cmd, const char *arg) { (void)fd; (void)cmd; (void)arg; }
void log_cmd_executed(int fd, const char *cmd, const char *status) { (void)fd; (void)cmd; (void)status; }
void log_cmd_rejected(int fd, const char *cmd, const char *reason) { (void)fd; (void)cmd; (void)reason; }
void log_auth_attempt(int fd, const char *role, const char *team) { (void)fd; (void)role; (void)team; }
void log_auth_ok(int fd, const char *role, const char *team) { (void)fd; (void)role; (void)team; }
void log_auth_fail(int fd, const char *reason) { (void)fd; (void)reason; }
void log_observer_connect(int fd) { (void)fd; }

void game_remove_observer(int fd) { g_obs_removed_fds[g_obs_removed_count++] = fd; }
int  game_kill_player(int fd) { g_killed_fds[g_killed_count++] = fd; return 0; }
int  game_register_player(int fd, char *team) { (void)fd; (void)team; return 0; }
int  game_register_observer(int fd) { (void)fd; return 0; }
int  game_execute_command(int fd, char *cmd, char *arg) { (void)fd; (void)cmd; (void)arg; return 0; }
int  game_execute_obs_action(int fd, char *cmd, char *arg) { (void)fd; (void)cmd; (void)arg; return 0; }
int  game_get_player_id_from_fd(int fd) { (void)fd; return -1; }
uint64_t game_next_deadline(void) { return UINT64_MAX; }
observer **game_get_observers(void) { return NULL; }
int  game_get_team_remaining_clients(int fd) { (void)fd; return 0; }
void game_get_map_size(int *x, int *y) { if (x) *x = 10; if (y) *y = 10; }
void game_get_player_spawn(int fd, int *x, int *y, int *o)
{
    (void)fd;
    if (x) *x = 0;
    if (y) *y = 0;
    if (o) *o = 0;
}
int  m_game_get_client_from_fd(int fd, client **out) { (void)fd; if (out) *out = NULL; return ERROR; }

int  time_api_update(time_api *_api) { (void)_api; return 0; }
struct timeval *time_api_next_timeout(time_api *_api, uint64_t d, struct timeval *b)
{
    (void)_api; (void)d; (void)b; return NULL;
}

/* Stubs for ssl_al.c and ssl_table.c (note: ssl_al.h defines close -> ws_close) */
int  init_ssl_al(char *cert, char *key, int port, int (*cb)(int))
{
    (void)cert; (void)key; (void)port; (void)cb; return 5;
}
void set_server_socket(int fd) { (void)fd; }
int  ssl_al_accept_client(void) { return -1; }
int  ws_send(int fd, const void *buf, size_t len, int flags)
{
    (void)fd; (void)flags;
    size_t n = len < sizeof(g_ws_payload) - 1 ? len : sizeof(g_ws_payload) - 1;
    memcpy(g_ws_payload, buf, n); g_ws_payload[n] = '\0';
    return (int)len;
}
int  ws_read(int fd, void *buf, size_t bufsize, int flags)
{
    (void)fd; (void)buf; (void)bufsize; (void)flags; return 0;
}
int  ws_close(int fd) { g_ws_closed_fds[g_ws_closed_count++] = fd; return 0; }
int  cleanup_ssl_al(void) { g_cleanup_ssl_al_calls++; return 0; }
void ssl_table_free(void) {}

#include "../../server/srcs/server/conn.c"
#include "../../server/srcs/server/line_buf.c"
int game_register_graphic(int fd) { (void)fd; return 0; }
int game_execute_gfx_command(int fd, char *line) { (void)fd; (void)line; return 0; }

#include "../../server/srcs/server/server.c"

void setUp(void)
{
    g_killed_count = 0;
    g_obs_removed_count = 0;
    g_ws_closed_count = 0;
    g_cleanup_ssl_al_calls = 0;
    FD_ZERO(&m_read_fds);
    m_sock_server = -1;
    m_max_fd = 0;
}

void tearDown(void) {}

void test_cleanup_server_skips_listening_socket_and_removes_only_clients(void)
{
    TEST_ASSERT_EQUAL_INT(SUCCESS, init_server(0, 4242, "c.pem", "k.pem"));
    /* m_sock_server is fd 5; simulate two connected clients on fds 8 and 11 */
    conn_register(8, CONN_KIND_WSS);
    conn_register(11, CONN_KIND_WSS);
    FD_SET(8, &m_read_fds);
    FD_SET(11, &m_read_fds);
    m_max_fd = 11;

    cleanup_server();

    /* Only client fds 8 and 11 must go through REMOVE_CLIENT; listener fd 5 is closed by cleanup_ssl_al */
    TEST_ASSERT_EQUAL_INT(2, g_killed_count);
    TEST_ASSERT_EQUAL_INT(8, g_killed_fds[0]);
    TEST_ASSERT_EQUAL_INT(11, g_killed_fds[1]);
    TEST_ASSERT_EQUAL_INT(2, g_obs_removed_count);
    TEST_ASSERT_EQUAL_INT(2, g_ws_closed_count);
    TEST_ASSERT_EQUAL_INT(1, g_cleanup_ssl_al_calls);
    TEST_ASSERT_FALSE(FD_ISSET(5, &m_read_fds));
}

static void plain_pair(int sv[2])
{
    TEST_ASSERT_EQUAL_INT(0, socketpair(AF_UNIX, SOCK_STREAM, 0, sv));
    TEST_ASSERT_EQUAL_INT(SUCCESS, conn_register(sv[0], CONN_KIND_PLAIN));
    TEST_ASSERT_EQUAL_INT(SUCCESS, conn_register(sv[1], CONN_KIND_PLAIN));
}
static void assert_plain_line(int fd, const char *expected)
{
    struct pollfd ready = {fd, POLLIN, 0};
    char buf[128] = {0};
    TEST_ASSERT_EQUAL_INT(1, poll(&ready, 1, 100));
    TEST_ASSERT_EQUAL_INT((int)strlen(expected), (int)read(fd, buf, sizeof(buf) - 1));
    TEST_ASSERT_EQUAL_STRING(expected, buf);
}
void test_plain_displacement_exact_subject_spelling_for_all_cardinal_bearings(void)
{
    int sv[2]; plain_pair(sv);
    const char *bearings[] = {"1", "3", "5", "7"};
    for (int i = 0; i < 4; ++i) {
        char expected[32];
        snprintf(expected, sizeof(expected), "deplacement %s\n", bearings[i]);
        TEST_ASSERT_EQUAL_INT(SUCCESS, server_create_response_to_command(sv[0], "deplacement", NULL, (char *)bearings[i]));
        assert_plain_line(sv[1], expected);
    }
    conn_close(sv[0]); conn_close(sv[1]);
}
void test_wss_displacement_keeps_json_response_contract(void)
{
    TEST_ASSERT_EQUAL_INT(SUCCESS, conn_register(42, CONN_KIND_WSS));
    TEST_ASSERT_EQUAL_INT(SUCCESS, server_create_response_to_command(42, "deplacement", NULL, "7"));
    cJSON *json = cJSON_Parse(g_ws_payload);
    TEST_ASSERT_NOT_NULL(json);
    TEST_ASSERT_EQUAL_STRING("response", cJSON_GetObjectItem(json, "type")->valuestring);
    TEST_ASSERT_EQUAL_STRING("deplacement", cJSON_GetObjectItem(json, "cmd")->valuestring);
    TEST_ASSERT_EQUAL_STRING("7", cJSON_GetObjectItem(json, "status")->valuestring);
    cJSON_Delete(json); conn_close(42);
}
void test_plain_incantation_progress_and_terminal_framing_are_unchanged(void)
{
    int sv[2]; plain_pair(sv);
    TEST_ASSERT_EQUAL_INT(SUCCESS, server_create_response_to_command(sv[0], "incantation", NULL, "in_progress"));
    assert_plain_line(sv[1], "elevation en cours\n");
    TEST_ASSERT_EQUAL_INT(SUCCESS, server_create_response_to_command(sv[0], "incantation", NULL, "ok"));
    struct pollfd ready = {sv[1], POLLIN, 0};
    TEST_ASSERT_EQUAL_INT(0, poll(&ready, 1, 0));
    TEST_ASSERT_EQUAL_INT(SUCCESS, server_create_response_msg(sv[0], "event", NULL, "level_up"));
    assert_plain_line(sv[1], "niveau actuel : 1\n");
    conn_close(sv[0]); conn_close(sv[1]);
}

int main(void)
{
    UNITY_BEGIN();
    RUN_TEST(test_plain_incantation_progress_and_terminal_framing_are_unchanged);
    RUN_TEST(test_wss_displacement_keeps_json_response_contract);
    RUN_TEST(test_plain_displacement_exact_subject_spelling_for_all_cardinal_bearings);
    RUN_TEST(test_cleanup_server_skips_listening_socket_and_removes_only_clients);
    return UNITY_END();
}
