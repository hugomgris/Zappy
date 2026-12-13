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

/* ---- Recording link-seam stubs ---- */
#define SENT_BUF_CAP 16384
static char g_gfx_stream[SENT_BUF_CAP];
static int  g_gfx_fd_filter = 77;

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
    cmds[EXPULSE].delay = 7;
    cmds[FORK].delay = 42;
}
void parse_set_nb_clients(int *dst) { *dst = 4; }
void parse_set_respawn_context(spawn_ctx *dst) { memset(dst, 0, sizeof(*dst)); }
bool parse_respawn_resources(void) { return false; }

int server_send(int fd, char *msg)
{
    if (fd == g_gfx_fd_filter && msg)
    {
        size_t cur = strlen(g_gfx_stream);
        size_t len = strlen(msg);
        if (cur + len + 1 < SENT_BUF_CAP)
            memcpy(g_gfx_stream + cur, msg, len + 1);
    }
    return 0;
}

int server_create_response_to_command(int fd, char *cmd, char *arg, char *status)
{
    (void)fd; (void)cmd; (void)arg; (void)status;
    return 0;
}
int server_create_response_msg(int fd, char *cmd, char *arg, char *status)
{
    (void)fd; (void)cmd; (void)arg; (void)status;
    return 0;
}
int server_send_json(int fd, void *json) { (void)fd; (void)json; return 0; }
int server_remove_client(int fd) { (void)fd; return 0; }
void server_notify_observers_broadcast(cJSON *notification) { (void)notification; }

#include "../../server/srcs/time_api/time_api.c"
#include "../../server/srcs/game/game.c"

static void reset_stream(void)
{
    g_gfx_stream[0] = '\0';
}

void setUp(void)
{
    char *teams[] = { "alpha", "beta", NULL };
    memset(&m_server, 0, sizeof(m_server));
    m_eggs = NULL;
    m_egg_count = 0;
    m_next_player_id = 1;
    m_winner_team_id = -1;
    reset_stream();
    TEST_ASSERT_EQUAL_INT(SUCCESS, time_api_init_local(100));
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_init(4, 3, teams, 2));
}

void tearDown(void)
{
    while (m_eggs)
    {
        t_egg *e = m_eggs;
        FT_LIST_POP(&m_eggs, e);
        free(e);
    }
    game_clean();
    time_api_free(NULL);
}

void test_graphic_initial_dump_orientation_and_eggs(void)
{
    client *c = NULL;
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "alpha"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(10, &c));
    c->player->pos.x = 2;
    c->player->pos.y = 1;
    c->player->dir   = NORTH; /* enum 0 -> RFC wire 1 */

    m_command_fork(c->player, NULL);

    reset_stream();
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_graphic(g_gfx_fd_filter));

    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "msz 4 3\n"));
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "sgt 100\n"));
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "bct 0 0 "));
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "bct 3 2 "));
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "tna alpha\ntna beta\n"));
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "pnw #1 2 1 1 1 alpha\n"));
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "enw #0 #1 2 1\n"));
}

void test_ppo_pushed_on_movement_and_turns_with_1_to_4_orientation(void)
{
    client *c = NULL;
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "alpha"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(10, &c));
    /* Relink onto (1, 1) facing NORTH (wire 1) */
    m_game_move_player(c->player, 1, 1);
    c->player->dir = NORTH;

    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_graphic(g_gfx_fd_filter));
    reset_stream();

    m_command_droite(c->player, NULL); /* EAST -> wire 2 */
    TEST_ASSERT_EQUAL_STRING("ppo #1 1 1 2\n", g_gfx_stream);

    reset_stream();
    m_command_avance(c->player, NULL); /* (2, 1) EAST -> wire 2 */
    TEST_ASSERT_EQUAL_STRING("ppo #1 2 1 2\n", g_gfx_stream);

    reset_stream();
    m_command_gauche(c->player, NULL); /* NORTH -> wire 1 */
    TEST_ASSERT_EQUAL_STRING("ppo #1 2 1 1\n", g_gfx_stream);

    reset_stream();
    m_command_gauche(c->player, NULL); /* WEST -> wire 4 */
    TEST_ASSERT_EQUAL_STRING("ppo #1 2 1 4\n", g_gfx_stream);
}

void test_gfx_queries_and_error_codes(void)
{
    client *c = NULL;
    char cmd_buf[64];

    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "alpha"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(10, &c));
    m_game_move_player(c->player, 1, 2);
    c->player->dir = SOUTH; /* wire 3 */

    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_graphic(g_gfx_fd_filter));

    reset_stream();
    strcpy(cmd_buf, "ppo #1");
    game_execute_gfx_command(g_gfx_fd_filter, cmd_buf);
    TEST_ASSERT_EQUAL_STRING("ppo #1 1 2 3\n", g_gfx_stream);

    reset_stream();
    strcpy(cmd_buf, "plv #1");
    game_execute_gfx_command(g_gfx_fd_filter, cmd_buf);
    TEST_ASSERT_EQUAL_STRING("plv #1 1\n", g_gfx_stream);

    reset_stream();
    strcpy(cmd_buf, "sst 250");
    game_execute_gfx_command(g_gfx_fd_filter, cmd_buf);
    TEST_ASSERT_EQUAL_STRING("sst 250\n", g_gfx_stream);
    TEST_ASSERT_EQUAL_INT(250, time_api_get_local()->t);

    reset_stream();
    strcpy(cmd_buf, "ppo #999");
    game_execute_gfx_command(g_gfx_fd_filter, cmd_buf);
    TEST_ASSERT_EQUAL_STRING("sbp\n", g_gfx_stream);

    reset_stream();
    strcpy(cmd_buf, "bct 99 0");
    game_execute_gfx_command(g_gfx_fd_filter, cmd_buf);
    TEST_ASSERT_EQUAL_STRING("sbp\n", g_gfx_stream);

    reset_stream();
    strcpy(cmd_buf, "bogus");
    game_execute_gfx_command(g_gfx_fd_filter, cmd_buf);
    TEST_ASSERT_EQUAL_STRING("suc\n", g_gfx_stream);
}

int main(void)
{
    UNITY_BEGIN();
    RUN_TEST(test_graphic_initial_dump_orientation_and_eggs);
    RUN_TEST(test_ppo_pushed_on_movement_and_turns_with_1_to_4_orientation);
    RUN_TEST(test_gfx_queries_and_error_codes);
    return UNITY_END();
}

conn_kind_t conn_get_kind(int fd) { (void)fd; return CONN_KIND_WSS; }
