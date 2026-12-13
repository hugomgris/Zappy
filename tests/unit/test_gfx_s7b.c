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

#define SENT_BUF_CAP 32768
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
    cmds[PREND].delay = 7;
    cmds[POSE].delay = 7;
    cmds[EXPULSE].delay = 7;
    cmds[BROADCAST].delay = 7;
    cmds[INCANTATION].delay = 0;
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

static void reset_stream(void) { g_gfx_stream[0] = '\0'; }

void setUp(void)
{
    char *teams[] = { "alpha", "beta", NULL };
    memset(&m_server, 0, sizeof(m_server));
    m_eggs = NULL;
    m_egg_count = 0;
    m_next_player_id = 1;
    m_winner_team_id = -1;
    m_easy_ascension_mode = 0;
    reset_stream();
    TEST_ASSERT_EQUAL_INT(SUCCESS, time_api_init_local(100));
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_init(5, 5, teams, 2));
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_graphic(g_gfx_fd_filter));
    reset_stream();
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

void test_pnw_pbc_pgt_pdr_pex_and_pdi(void)
{
    client *c1 = NULL, *c2 = NULL;

    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "alpha"));
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "pnw #1 "));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(10, &c1));
    m_game_move_player(c1->player, 2, 2);
    c1->player->dir = EAST;

    reset_stream();
    m_command_broadcast(c1->player, "hello gfx");
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "pbc #1 hello gfx\n"));

    /* Drop nourriture (resource 0) then pick it back up */
    reset_stream();
    m_command_pose(c1->player, "nourriture");
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "pdr #1 0\n"));
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "pin #1 2 2 "));
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "bct 2 2 "));

    reset_stream();
    m_command_prend(c1->player, "nourriture");
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "pgt #1 0\n"));
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "pin #1 2 2 "));
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "bct 2 2 "));

    /* Expulse pushes c2 and emits pex #1 + ppo #2 */
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(11, "beta"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(11, &c2));
    m_game_move_player(c2->player, 2, 2);
    c2->player->dir = NORTH;

    reset_stream();
    m_command_expulse(c1->player, NULL);
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "pex #1\n"));
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "ppo #2 3 2 1\n"));

    /* Player death emits pdi #2 */
    reset_stream();
    c2->player->inv.nourriture = 0;
    game_player_die(c2);
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "pdi #2\n"));
}

void test_egg_lifecycle_pfk_enw_eht_ebo_and_edi(void)
{
    client *c1 = NULL;
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "alpha"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(10, &c1));
    m_game_move_player(c1->player, 1, 1);

    /* Fork emits pfk + enw */
    reset_stream();
    m_command_fork(c1->player, NULL);
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "pfk #1\n"));
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "enw #0 #1 1 1\n"));

    /* Hatch emits eht #0 */
    t_egg *egg = FT_LIST_GET_FIRST(&m_eggs);
    TEST_ASSERT_NOT_NULL(egg);
    reset_stream();
    m_egg_create_player(egg, NULL);
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "eht #0\n"));

    /* Claiming hatched egg emits ebo #0 + pnw #2 */
    reset_stream();
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(12, "alpha"));
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "ebo #0\n"));
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "pnw #2 1 1 "));

    /* Second egg hatches then dies unclaimed -> emits edi #1 */
    m_command_fork(c1->player, NULL);
    t_egg *egg2 = FT_LIST_GET_LAST(&m_eggs);
    TEST_ASSERT_NOT_NULL(egg2);
    m_egg_create_player(egg2, NULL);
    client *egg_c = NULL;
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_player_id(3, &egg_c));
    egg_c->player->inv.nourriture = 0;
    reset_stream();
    game_player_die(egg_c);
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "edi #1\n"));
}

void test_incantation_pic_pie_plv_and_seg(void)
{
    client *c1 = NULL;
    TEST_ASSERT_EQUAL_INT(SUCCESS, game_register_player(10, "alpha"));
    TEST_ASSERT_EQUAL_INT(SUCCESS, m_game_get_client_from_fd(10, &c1));
    m_game_move_player(c1->player, 3, 3);
    MAP(3, 3)->items.linemate = 1;

    /* Start incantation -> pic 3 3 1 #1 */
    reset_stream();
    m_command_incantation(c1->player, NULL);
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "pic 3 3 1 #1\n"));

    /* Complete incantation -> pie 3 3 1, plv #1 2, bct 3 3 */
    reset_stream();
    m_command_real_incantation(c1->player, "1");
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "pie 3 3 1\n"));
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "plv #1 2\n"));
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "bct 3 3 "));

    /* Victory -> seg alpha */
    m_easy_ascension_mode = 1;
    c1->player->level = LEVEL_MAX + 1;
    reset_stream();
    m_game_update_winner_state();
    TEST_ASSERT_NOT_NULL(strstr(g_gfx_stream, "seg alpha\n"));
}

int main(void)
{
    UNITY_BEGIN();
    RUN_TEST(test_pnw_pbc_pgt_pdr_pex_and_pdi);
    RUN_TEST(test_egg_lifecycle_pfk_enw_eht_ebo_and_edi);
    RUN_TEST(test_incantation_pic_pie_plv_and_seg);
    return UNITY_END();
}

conn_kind_t conn_get_kind(int fd) { (void)fd; return CONN_KIND_WSS; }
