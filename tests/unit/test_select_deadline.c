#include "vendor/unity.h"
#include "time_api.h"
#include "game.h"
#include "log.h"
#include "config_file.h"
#include <cJSON.h>
#include <stdarg.h>
#include <stdint.h>
#include <string.h>

/* ---- Link-seam stubs for log.c, config_file.c, server.c ---- */
void log_msg(log_level level, const char *fmt, ...) { (void)level; (void)fmt; }
void log_time_paused(unsigned long at_units) { (void)at_units; }
void log_time_resumed(unsigned long at_units, long paused_duration_ms) { (void)at_units; (void)paused_duration_ms; }
void log_time_tick(unsigned long old_units, unsigned long new_units) { (void)old_units; (void)new_units; }

void parse_set_life_unit(int *dst) { *dst = 126; }
void parse_set_start_life_units(int *dst) { *dst = 10; }
void parse_set_initial_density(spawn_ctx *dst) { memset(dst, 0, sizeof(*dst)); }
void parse_set_commands_delay(command cmds[MAX_COMMANDS]) { (void)cmds; }
void parse_set_nb_clients(int *dst) { *dst = 4; }
void parse_set_respawn_context(spawn_ctx *dst) { memset(dst, 0, sizeof(*dst)); }
bool parse_respawn_resources(void) { return false; }

int server_create_response_msg(int fd, char *cmd, char *arg, char *status)
{
    (void)fd; (void)cmd; (void)arg; (void)status;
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

#include "../../server/srcs/time_api/time_api.c"
#include "../../server/srcs/game/game.c"

void setUp(void)
{
    char *teams[] = { "team1", NULL };
    memset(&m_server, 0, sizeof(m_server));
    m_eggs = NULL;
    m_egg_count = 0;
    TEST_ASSERT_EQUAL_INT(SUCCESS, time_api_init_local(100));
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_init(10, 10, teams, 1));
}

void tearDown(void)
{
    while (m_eggs)
    {
        t_egg *e = m_eggs;
        FT_LIST_POP_FIRST(&m_eggs);
        free(e);
    }
    game_clean();
    time_api_free(NULL);
}

void test_timeout_is_null_when_paused(void)
{
    struct timeval buf = { 99, 99 };
    /* time_api starts paused */
    struct timeval *tv = time_api_next_timeout(NULL, 5, &buf);
    TEST_ASSERT_NULL(tv);
}

void test_timeout_is_null_when_nothing_scheduled(void)
{
    struct timeval buf = { 99, 99 };
    time_api_run(NULL);
    struct timeval *tv = time_api_next_timeout(NULL, UINT64_MAX, &buf);
    TEST_ASSERT_NULL(tv);
}

void test_timeout_is_zero_when_deadline_already_due(void)
{
    struct timeval buf = { 99, 99 };
    time_api_run(NULL);
    m_time->current_time_units = 10;

    struct timeval *tv = time_api_next_timeout(NULL, 10, &buf);
    TEST_ASSERT_EQUAL_PTR(&buf, tv);
    TEST_ASSERT_EQUAL_INT(0, (int)tv->tv_sec);
    TEST_ASSERT_EQUAL_INT(0, (int)tv->tv_usec);

    tv = time_api_next_timeout(NULL, 4, &buf);
    TEST_ASSERT_EQUAL_PTR(&buf, tv);
    TEST_ASSERT_EQUAL_INT(0, (int)tv->tv_sec);
    TEST_ASSERT_EQUAL_INT(0, (int)tv->tv_usec);
}

void test_timeout_computes_exact_ms_until_next_deadline(void)
{
    struct timeval buf;
    time_api *api = time_api_init(10); /* 1 unit = 100 ms */
    long now = get_current_time_ms();
    api->paused_ms = 0;
    api->start_time_ms = now;
    api->current_time_units = 0;

    /* 7 units at t=10 -> 700 ms */
    struct timeval *tv = time_api_next_timeout(api, 7, &buf);
    TEST_ASSERT_EQUAL_PTR(&buf, tv);
    long wait_ms = tv->tv_sec * 1000L + tv->tv_usec / 1000L;
    TEST_ASSERT_INT_WITHIN(5, 700, (int)wait_ms);

    time_api_free(api);
}

void test_game_next_deadline_picks_earliest_across_all_queues(void)
{
    /* Empty world with respawn disabled -> UINT64_MAX */
    TEST_ASSERT_EQUAL_UINT64(UINT64_MAX, game_next_deadline());

    /* Register a player: die_time = 0 + 126 * 10 = 1260 */
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "team1"));
    TEST_ASSERT_EQUAL_UINT64(1260, game_next_deadline());

    /* Schedule an egg hatching at 600 -> beats 1260 */
    t_egg *egg = malloc(sizeof(t_egg));
    memset(egg, 0, sizeof(*egg));
    time_api_schedule_single_event(NULL, &egg->event, 600, NULL, NULL, NULL);
    FT_LIST_ADD_LAST(&m_eggs, egg);
    TEST_ASSERT_EQUAL_UINT64(600, game_next_deadline());

    /* Schedule a server event at 200 -> beats 600 */
    time_api_schedule_client_event(NULL, &m_server.event_buffer, 200, NULL, NULL, NULL);
    TEST_ASSERT_EQUAL_UINT64(200, game_next_deadline());

    /* Schedule a client command at 7 -> beats 200 */
    client *c = NULL;
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(10, &c));
    time_api_schedule_client_event(NULL, &c->event_buffer, 7, NULL, NULL, NULL);
    TEST_ASSERT_EQUAL_UINT64(7, game_next_deadline());
}

int main(void)
{
    UNITY_BEGIN();
    RUN_TEST(test_timeout_is_null_when_paused);
    RUN_TEST(test_timeout_is_null_when_nothing_scheduled);
    RUN_TEST(test_timeout_is_zero_when_deadline_already_due);
    RUN_TEST(test_timeout_computes_exact_ms_until_next_deadline);
    RUN_TEST(test_game_next_deadline_picks_earliest_across_all_queues);
    return UNITY_END();
}

conn_kind_t conn_get_kind(int fd) { (void)fd; return CONN_KIND_WSS; }
