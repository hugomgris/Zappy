#include "vendor/unity.h"
#include "time_api.h"
#include "game.h"
#include "log.h"
#include "config_file.h"
#include <cJSON.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

/* ---- Recording link-seam stubs ---- */
static int  g_warn_or_err_logs = 0;
static char g_last_resp_cmd[64];
static char g_last_resp_status[64];

void log_msg(log_level level, const char *fmt, ...)
{
    (void)fmt;
    if (level <= LOG_LEVEL_WARN)
        g_warn_or_err_logs++;
}
void log_time_paused(unsigned long at_units) { (void)at_units; }
void log_time_resumed(unsigned long at_units, long paused_duration_ms) { (void)at_units; (void)paused_duration_ms; }
void log_time_tick(unsigned long old_units, unsigned long new_units) { (void)old_units; (void)new_units; }

void parse_set_life_unit(int *dst) { *dst = 126; }
void parse_set_start_life_units(int *dst) { *dst = 10; }
void parse_set_initial_density(spawn_ctx *dst) { memset(dst, 0, sizeof(*dst)); }
void parse_set_commands_delay(command cmds[MAX_COMMANDS])
{
    cmds[AVANCE].delay = 7;
    cmds[PREND].delay = 7;
    cmds[POSE].delay = 7;
    cmds[INCANTATION].delay = 300;
}
void parse_set_nb_clients(int *dst) { *dst = 4; }
void parse_set_respawn_context(spawn_ctx *dst) { memset(dst, 0, sizeof(*dst)); }
bool parse_respawn_resources(void) { return false; }

int server_create_response_to_command(int fd, char *cmd, char *arg, char *status)
{
    (void)fd; (void)arg;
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
    unsetenv("ZAPPY_EASY_ASCENSION");
    memset(&m_server, 0, sizeof(m_server));
    m_eggs = NULL;
    m_egg_count = 0;
    g_warn_or_err_logs = 0;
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

void test_failed_incantation_preserves_stones_on_tile(void)
{
    client *c1 = NULL;
    client *c2 = NULL;
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "team1"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(11, "team1"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(10, &c1));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(11, &c2));

    /* Put both players at level 2 on tile (0,0) with exact L2->L3 stones */
    m_game_move_player(c1->player, 0, 0);
    m_game_move_player(c2->player, 0, 0);
    c1->player->level = 2;
    c2->player->level = 2;

    tile *t = MAP(0, 0);
    memset(&t->items, 0, sizeof(t->items));
    t->items.linemate = 1;
    t->items.deraumere = 1;
    t->items.sibur = 1;

    /* Start incantation at t=0 -> should reply in_progress */
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_execute_command(10, "incantation", NULL));
    game_play();
    TEST_ASSERT_EQUAL_STRING("in_progress", g_last_resp_status);

    /* Partner walks away before t=300 -> ritual fails at t=300 */
    m_game_move_player(c2->player, 1, 0);
    m_time->current_time_units = 300;
    game_play();

    TEST_ASSERT_EQUAL_STRING("ko", g_last_resp_status);
    TEST_ASSERT_EQUAL_INT(2, c1->player->level);
    /* Stones MUST NOT be lost when the ritual fails */
    TEST_ASSERT_EQUAL_INT(1, t->items.linemate);
    TEST_ASSERT_EQUAL_INT(1, t->items.deraumere);
    TEST_ASSERT_EQUAL_INT(1, t->items.sibur);
}

void test_incantation_fails_if_stone_stolen_mid_ritual_and_consumes_on_success(void)
{
    client *c1 = NULL;
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "team1"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(10, &c1));

    m_game_move_player(c1->player, 2, 2);
    tile *t = MAP(2, 2);
    memset(&t->items, 0, sizeof(t->items));
    t->items.linemate = 1;

    /* Start L1->L2 incantation, then remove linemate mid-ritual -> must fail at t=300 */
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_execute_command(10, "incantation", NULL));
    game_play();
    TEST_ASSERT_EQUAL_STRING("in_progress", g_last_resp_status);
    TEST_ASSERT_EQUAL_INT(1, t->items.linemate);

    t->items.linemate = 0;
    m_time->current_time_units = 300;
    game_play();
    TEST_ASSERT_EQUAL_STRING("ko", g_last_resp_status);
    TEST_ASSERT_EQUAL_INT(1, c1->player->level);

    /* Put linemate back and run full ritual undisturbed -> consumes stone & levels up */
    t->items.linemate = 1;
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_execute_command(10, "incantation", NULL));
    game_play();
    TEST_ASSERT_EQUAL_STRING("in_progress", g_last_resp_status);

    m_time->current_time_units = 600;
    game_play();
    TEST_ASSERT_EQUAL_STRING("ok", g_last_resp_status);
    TEST_ASSERT_EQUAL_INT(2, c1->player->level);
    TEST_ASSERT_EQUAL_INT(0, t->items.linemate);
}

void test_prend_pose_and_failed_incantation_emit_no_stdout_or_warn_logs(void)
{
    client *c1 = NULL;
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "team1"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(10, &c1));

    tile *t = MAP(c1->player->pos.x, c1->player->pos.y);
    memset(&t->items, 0, sizeof(t->items));
    g_warn_or_err_logs = 0;

    /* Capture stdout across pose, prend, and a failed incantation pre-check */
    fflush(stdout);
    int saved_stdout = dup(STDOUT_FILENO);
    int pipefd[2];
    TEST_ASSERT_EQUAL_INT(0, pipe(pipefd));
    dup2(pipefd[1], STDOUT_FILENO);
    close(pipefd[1]);

    TEST_ASSERT_EQUAL_INT(SUCCESS, game_execute_command(10, "pose", "nourriture"));
    m_time->current_time_units = 7;
    game_play();

    TEST_ASSERT_EQUAL_INT(SUCCESS, game_execute_command(10, "prend", "nourriture"));
    m_time->current_time_units = 14;
    game_play();

    TEST_ASSERT_EQUAL_INT(SUCCESS, game_execute_command(10, "incantation", NULL));
    game_play();

    fflush(stdout);
    dup2(saved_stdout, STDOUT_FILENO);
    close(saved_stdout);

    char buf[256];
    ssize_t n = read(pipefd[0], buf, sizeof(buf));
    close(pipefd[0]);

    TEST_ASSERT_EQUAL_INT(0, (int)n);
    TEST_ASSERT_EQUAL_INT(0, g_warn_or_err_logs);
}

void test_incantation_and_following_move_respect_300_and_307_unit_boundaries(void)
{
    client *c = NULL;
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "team1"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(10, &c));
    m_game_move_player(c->player, 2, 2); c->player->dir = NORTH;
    tile *t = MAP(2, 2); memset(&t->items, 0, sizeof(t->items)); t->items.linemate = 1;
    TEST_ASSERT_EQUAL_INT(300, m_incantation_time);
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_execute_command(10, "incantation", NULL));
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_execute_command(10, "avance", NULL));
    game_play();
    TEST_ASSERT_EQUAL_STRING("in_progress", g_last_resp_status);
    const uint64_t before[] = {120, 299};
    for (int i = 0; i < 2; ++i) {
        m_time->current_time_units = before[i]; game_play();
        TEST_ASSERT_EQUAL_INT(1, c->player->level);
        TEST_ASSERT_EQUAL_INT(1, t->items.linemate);
        TEST_ASSERT_EQUAL_INT(2, c->player->pos.y);
    }
    m_time->current_time_units = 300; game_play();
    TEST_ASSERT_EQUAL_INT(2, c->player->level);
    TEST_ASSERT_EQUAL_INT(0, t->items.linemate);
    TEST_ASSERT_EQUAL_INT(2, c->player->pos.y);
    m_time->current_time_units = 306; game_play();
    TEST_ASSERT_EQUAL_INT(2, c->player->pos.y);
    m_time->current_time_units = 307; game_play();
    TEST_ASSERT_EQUAL_INT(1, c->player->pos.y);
    TEST_ASSERT_EQUAL_STRING("avance", g_last_resp_cmd);
}

int main(void)
{
    UNITY_BEGIN();
    RUN_TEST(test_incantation_and_following_move_respect_300_and_307_unit_boundaries);
    RUN_TEST(test_failed_incantation_preserves_stones_on_tile);
    RUN_TEST(test_incantation_fails_if_stone_stolen_mid_ritual_and_consumes_on_success);
    RUN_TEST(test_prend_pose_and_failed_incantation_emit_no_stdout_or_warn_logs);
    return UNITY_END();
}

conn_kind_t conn_get_kind(int fd) { (void)fd; return CONN_KIND_WSS; }
