#include "vendor/unity.h"
#include "time_api.h"
#include "game.h"
#include "log.h"
#include "config_file.h"
#include <cJSON.h>
#include <stdarg.h>
#include <stdint.h>
#include <string.h>

/* ---- Link-seam stubs & response recorder ---- */
static int  g_resp_count = 0;
static int  g_last_resp_fd = -1;
static char g_last_resp_cmd[64];
static char g_last_resp_status[64];

void log_msg(log_level level, const char *fmt, ...) { (void)level; (void)fmt; }
void log_time_paused(unsigned long at_units) { (void)at_units; }
void log_time_resumed(unsigned long at_units, long paused_duration_ms) { (void)at_units; (void)paused_duration_ms; }
void log_time_tick(unsigned long old_units, unsigned long new_units) { (void)old_units; (void)new_units; }

void parse_set_life_unit(int *dst) { *dst = 126; }
void parse_set_start_life_units(int *dst) { *dst = 10; }
void parse_set_initial_density(spawn_ctx *dst) { memset(dst, 0, sizeof(*dst)); }
void parse_set_commands_delay(command cmds[MAX_COMMANDS])
{
    cmds[AVANCE].delay = 7;
    cmds[DROITE].delay = 7;
    cmds[GAUCHE].delay = 7;
    cmds[VOIR].delay = 7;
    cmds[INVENTAIRE].delay = 1;
    cmds[PREND].delay = 7;
    cmds[POSE].delay = 7;
    cmds[EXPULSE].delay = 7;
    cmds[BROADCAST].delay = 7;
    cmds[INCANTATION].delay = 300;
    cmds[FORK].delay = 42;
    cmds[CONNECT_NBR].delay = 0;
}
void parse_set_nb_clients(int *dst) { *dst = 4; }
void parse_set_respawn_context(spawn_ctx *dst) { memset(dst, 0, sizeof(*dst)); }
bool parse_respawn_resources(void) { return false; }

int server_create_response_to_command(int fd, char *cmd, char *arg, char *status)
{
    (void)arg;
    g_resp_count++;
    g_last_resp_fd = fd;
    snprintf(g_last_resp_cmd, sizeof(g_last_resp_cmd), "%s", cmd ? cmd : "");
    snprintf(g_last_resp_status, sizeof(g_last_resp_status), "%s", status ? status : "");
    return 0;
}
int server_create_response_msg(int fd, char *cmd, char *arg, char *status)
{
    (void)fd; (void)cmd; (void)arg; (void)status;
    return 0;
}
int server_send(int fd, char *msg) { (void)fd; (void)msg; return 0; }
int server_send_json(int fd, void *json) { (void)fd; (void)json; return 0; }
int server_remove_client(int fd) { (void)fd; return 0; }
void server_notify_observers_broadcast(cJSON *notification) { (void)notification; }

#include "../../server/srcs/time_api/time_api.c"
#include "../../server/srcs/game/game.c"

void setUp(void)
{
    char *teams[] = { "team1", NULL };
    memset(&m_server, 0, sizeof(m_server));
    m_eggs = NULL;
    m_egg_count = 0;
    g_resp_count = 0;
    g_last_resp_fd = -1;
    g_last_resp_cmd[0] = '\0';
    g_last_resp_status[0] = '\0';
    TEST_ASSERT_EQUAL_INT(SUCCESS, time_api_init_local(100));
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_init(10, 10, teams, 1));
    time_api_run(NULL);
    m_time->current_time_units = 0;
}

void tearDown(void)
{
    game_clean();
    time_api_free(NULL);
}

void test_max_events_cap_is_10_and_drops_11th_without_leaking(void)
{
    client *c = NULL;
    TEST_ASSERT_EQUAL_INT(10, MAX_EVENTS);
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "team1"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(10, &c));

    for (int i = 0; i < 10; i++)
        TEST_ASSERT_EQUAL_INT(SUCCESS, game_execute_command(10, "prend", "linemate"));
    TEST_ASSERT_EQUAL_INT(10, c->event_buffer.count);

    /* 11th and 12th commands must be dropped silently without leaking strdup'd arg */
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_execute_command(10, "prend", "linemate"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_execute_command(10, "broadcast", "hello world"));
    TEST_ASSERT_EQUAL_INT(10, c->event_buffer.count);
    TEST_ASSERT_EQUAL_INT(0, g_resp_count);
}

void test_command_delays_chain_back_to_back(void)
{
    client *c = NULL;
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "team1"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(10, &c));

    for (int i = 0; i < 5; i++)
        TEST_ASSERT_EQUAL_INT(SUCCESS, game_execute_command(10, "avance", NULL));

    TEST_ASSERT_EQUAL_INT(5, c->event_buffer.count);
    for (int i = 0; i < 5; i++)
    {
        int idx = (c->event_buffer.head + i) % MAX_EVENTS;
        TEST_ASSERT_EQUAL_UINT64((uint64_t)(7 * (i + 1)), c->event_buffer.events[idx].exec_time);
    }

    /* At t=7 only the first avance completes; the 5th waits until t=35 */
    m_time->current_time_units = 7;
    game_play();
    TEST_ASSERT_EQUAL_INT(1, g_resp_count);
    TEST_ASSERT_EQUAL_INT(4, c->event_buffer.count);

    m_time->current_time_units = 28;
    for (int step = 0; step < 3; step++)
        game_play();
    TEST_ASSERT_EQUAL_INT(4, g_resp_count);
    TEST_ASSERT_EQUAL_INT(1, c->event_buffer.count);

    m_time->current_time_units = 34;
    game_play();
    TEST_ASSERT_EQUAL_INT(4, g_resp_count);

    m_time->current_time_units = 35;
    game_play();
    TEST_ASSERT_EQUAL_INT(5, g_resp_count);
    TEST_ASSERT_EQUAL_INT(0, c->event_buffer.count);
}

void test_new_command_after_overdue_tail_anchors_to_current_time(void)
{
    client *c = NULL;
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "team1"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(10, &c));

    /* Queue one avance at t=0 -> exec_time = 7 */
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_execute_command(10, "avance", NULL));
    /* Clock advances to t=20 before game_play() pops the first event */
    m_time->current_time_units = 20;
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_execute_command(10, "droite", NULL));

    int second = (c->event_buffer.head + 1) % MAX_EVENTS;
    TEST_ASSERT_EQUAL_UINT64(27, c->event_buffer.events[second].exec_time);
}

void test_ring_buffer_wraparound_chains_and_caps_accurately(void)
{
    client *c = NULL;
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "team1"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(10, &c));

    /* Advance head/tail to index 7 so the next 10 events wrap around MAX_EVENTS (10) */
    for (int i = 0; i < 7; i++)
    {
        TEST_ASSERT_EQUAL_INT(SUCCESS, game_execute_command(10, "avance", NULL));
        m_time->current_time_units += 7;
        game_play();
    }
    TEST_ASSERT_EQUAL_INT(0, c->event_buffer.count);
    TEST_ASSERT_EQUAL_INT(7, c->event_buffer.head);
    TEST_ASSERT_EQUAL_INT(7, c->event_buffer.tail);

    /* Now queue 11 commands starting at t=49 across the wraparound boundary */
    for (int i = 0; i < 11; i++)
        TEST_ASSERT_EQUAL_INT(SUCCESS, game_execute_command(10, "avance", NULL));

    TEST_ASSERT_EQUAL_INT(10, c->event_buffer.count);
    for (int i = 0; i < 10; i++)
    {
        int idx = (c->event_buffer.head + i) % MAX_EVENTS;
        TEST_ASSERT_EQUAL_UINT64((uint64_t)(49 + 7 * (i + 1)), c->event_buffer.events[idx].exec_time);
    }
}

void test_unknown_command_replies_ko_immediately(void)
{
    client *c = NULL;
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "team1"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(10, &c));

    TEST_ASSERT_EQUAL_INT(SUCCESS, game_execute_command(10, "not_a_cmd", NULL));
    TEST_ASSERT_EQUAL_INT(0, c->event_buffer.count);
    TEST_ASSERT_EQUAL_INT(1, g_resp_count);
    TEST_ASSERT_EQUAL_INT(10, g_last_resp_fd);
    TEST_ASSERT_EQUAL_STRING("not_a_cmd", g_last_resp_cmd);
    TEST_ASSERT_EQUAL_STRING("ko", g_last_resp_status);
}

void test_incantation_shifts_subsequent_queued_commands_by_incantation_time(void)
{
    client *c = NULL;
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "team1"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(10, &c));

    /* Put 1 linemate on the player's tile so level 1->2 incantation starts */
    MAP(c->player->pos.x, c->player->pos.y)->items.linemate = 1;

    TEST_ASSERT_EQUAL_INT(SUCCESS, game_execute_command(10, "incantation", NULL));
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_execute_command(10, "avance", NULL));

    /* Pop incantation at t=0 -> schedules real_incantation at 300 and shifts avance to 307 */
    game_play();
    TEST_ASSERT_EQUAL_INT(2, c->event_buffer.count);
    int head = c->event_buffer.head;
    int second = (head + 1) % MAX_EVENTS;
    TEST_ASSERT_EQUAL_UINT64(300, c->event_buffer.events[head].exec_time);
    TEST_ASSERT_EQUAL_UINT64(307, c->event_buffer.events[second].exec_time);
}

int main(void)
{
    UNITY_BEGIN();
    RUN_TEST(test_max_events_cap_is_10_and_drops_11th_without_leaking);
    RUN_TEST(test_command_delays_chain_back_to_back);
    RUN_TEST(test_new_command_after_overdue_tail_anchors_to_current_time);
    RUN_TEST(test_ring_buffer_wraparound_chains_and_caps_accurately);
    RUN_TEST(test_unknown_command_replies_ko_immediately);
    RUN_TEST(test_incantation_shifts_subsequent_queued_commands_by_incantation_time);
    return UNITY_END();
}

conn_kind_t conn_get_kind(int fd) { (void)fd; return CONN_KIND_WSS; }
